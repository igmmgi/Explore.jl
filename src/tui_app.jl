# ─── TUI Application ─────────────────────────────────────────────────
#
# Tachikoma-based terminal UI for browsing Julia data. Uses the Elm
# architecture: Model → update! → view.

@kwdef mutable struct ExploreApp <: Model
    quit::Bool = false

    # Root data being explored
    root_data::Any = nothing
    root_name::String = ""

    # Tree view for struct/dict/module browsing
    tree::TreeView = TreeView(TreeNode("empty"))

    # Table mode: when the selected node is a Tables.jl source
    table::Union{Nothing,PagedDataTable} = nothing
    table_source::Any = nothing
    show_table::Bool = false

    # Active tab: :tree or :table
    tabs::TabBar = TabBar(["Tree", "Table"]; focused=false)
    tab_available::Bool = false  # true when data supports table view

    # Focus management
    focus::Symbol = :tree  # :tree, :table

    # Detail panel
    detail_pane::ScrollPane = ScrollPane(String[])
    node_map::IdDict{TreeNode,ExploreNode} = IdDict{TreeNode,ExploreNode}()
end

should_quit(m::ExploreApp) = m.quit

function launch_tui(data, name::String)
    root = introspect(data, name; max_depth=2)
    node_map = IdDict{TreeNode,ExploreNode}()
    tree_root = to_tree_node(root, node_map)
    # Ensure root is expanded
    tree_root.expanded = true
    tree = TreeView(tree_root;
        block=Block(title=" $name ", box=BOX_ROUNDED,
            border_style=tstyle(:accent),
            title_style=tstyle(:title, bold=true)),
        focused=true,
        show_root=false,
        selected=1,
    )

    detail_pane = ScrollPane(String[]; block=Block(title=" Details ", box=BOX_ROUNDED,
        border_style=tstyle(:border),
        title_style=tstyle(:text_dim, bold=true)))

    model = ExploreApp(;
        root_data=data,
        root_name=name,
        tree,
        detail_pane,
        node_map,
    )

    _update_detail_pane!(model)

    app(model)
end


"""Check if an object can be viewed as a table."""
function _is_tableable(x)
    try
        Tables.istable(x) && return true
        if x isa AbstractVector && !isempty(x)
            T = eltype(x)
            return isstructtype(T) && fieldcount(T) > 0
        end
        return false
    catch
        return false
    end
end

"""Create a PagedDataTable from any Tables.jl source."""
function _make_paged_table(x)
    try
        table_src = x
        if !Tables.istable(x) && x isa AbstractVector && !isempty(x)
            T = eltype(x)
            if isstructtype(T) && fieldcount(T) > 0
                fns = fieldnames(T)
                limit = min(length(x), 10_000)
                table_src = map(1:limit) do i
                    item = x[i]
                    NamedTuple{fns}(Tuple(getfield(item, f) for f in fns))
                end
            end
        end
        pdt = PagedDataTable(table_src; page_size=50)
        return pdt
    catch e
        @warn "Failed to create table view" exception = e
        return nothing
    end
end


function is_table_capturing_input(m::ExploreApp)
    m.focus == :table && m.table !== nothing && try
            m.table.filter_modal.visible ||
                m.table.search_visible ||
                m.table.goto_visible ||
                m.table.show_detail
        catch
            false
        end
end

function update!(m::ExploreApp, evt::KeyEvent)
    if is_table_capturing_input(m)
        handle_key!(m.table, evt)
        return
    end

    k = evt.key
    c = evt.char

    # Vim navigation: remap h/j/k/l → arrow keys
    if k == :char && c == 'j'; evt = KeyEvent(:down); k = :down
    elseif k == :char && c == 'k'; evt = KeyEvent(:up); k = :up
    elseif k == :char && c == 'h'; evt = KeyEvent(:left); k = :left
    elseif k == :char && c == 'l'; evt = KeyEvent(:right); k = :right
    end

    if k == :escape || (k == :char && c == 'q')
        m.quit = true
        return
    elseif k == :tab
        if m.tab_available
            m.show_table = !m.show_table
            set_value!(m.tabs, m.show_table ? 2 : 1)
            m.focus = m.show_table ? :table : :tree
            m.tree.focused = !m.show_table
            return
        end
    elseif k == :char && c == 'e'
        if m.focus == :tree
            _set_expanded_all!(m.tree.root, true)
            m.tree._flat_dirty = true
            return
        end
    elseif k == :char && c == 'c'
        if m.focus == :tree
            _set_expanded_all!(m.tree.root, false)
            m.tree._flat_dirty = true
            return
        end
    elseif m.focus == :table && m.table !== nothing
        t = m.table
        max_col = length(t.columns) - 1
        if k == :right
            t.col_offset = min(t.col_offset + 1, max_col)
            return
        elseif k == :left
            t.col_offset = max(t.col_offset - 1, 0)
            return
        elseif k == :shift_right
            t.col_offset = min(t.col_offset + 5, max_col)
            return
        elseif k == :shift_left
            t.col_offset = max(t.col_offset - 5, 0)
            return
        elseif k == :char && c == '>'
            t.col_offset = max_col
            return
        elseif k == :char && c == '<'
            t.col_offset = 0
            return
        end
    end

    if m.focus == :table && m.table !== nothing
        handle_key!(m.table, evt)
    else
        handle_key!(m.tree, evt)
        _maybe_load_children!(m)
        _update_detail_pane!(m)
    end
end

function update!(m::ExploreApp, evt::MouseEvent)
    if m.focus == :table && m.table !== nothing
        handle_mouse!(m.table, evt)
    else
        handle_mouse!(m.tree, evt)
        _maybe_load_children!(m)
        _update_detail_pane!(m)
    end
end

function _update_detail_pane!(m::ExploreApp)
    flat = Tachikoma._get_flat(m.tree)
    if 1 <= m.tree.selected <= length(flat)
        selected_tree_node = flat[m.tree.selected].node
        en = get(m.node_map, selected_tree_node, nothing)
        if en !== nothing
            set_content!(m.detail_pane, _make_detail_lines(en))
            is_tab = _is_tableable(en.raw_value)
            if is_tab
                if m.table === nothing || m.table_source !== en.raw_value
                    m.table = _make_paged_table(en.raw_value)
                    m.table_source = en.raw_value
                end
                m.tab_available = true
            elseif _is_tableable(m.root_data)
                if m.table === nothing || m.table_source !== m.root_data
                    m.table = _make_paged_table(m.root_data)
                    m.table_source = m.root_data
                end
                m.tab_available = true
            else
                m.tab_available = false
                m.table = nothing
                m.table_source = nothing
                if m.show_table
                    m.show_table = false
                    m.focus = :tree
                    m.tree.focused = true
                    set_value!(m.tabs, 1)
                end
            end
        end
    end
end

function _maybe_load_children!(m::ExploreApp)
    flat = Tachikoma._get_flat(m.tree)
    1 <= m.tree.selected <= length(flat) || return
    tn = flat[m.tree.selected].node
    tn.expanded || return
    length(tn.children) == 1 || return

    en = get(m.node_map, tn, nothing)
    en === nothing && return
    child_en = get(m.node_map, tn.children[1], nothing)
    (child_en !== nothing && child_en.name == _LAZY_SENTINEL) || return

    # Build real children from raw_value
    fresh = introspect(en.raw_value, en.name; max_depth=2)
    delete!(m.node_map, tn.children[1])
    empty!(tn.children)
    for c in fresh.children
        push!(tn.children, to_tree_node(c, m.node_map))
    end
    m.tree._flat_dirty = true
end

function _set_expanded_all!(node::TreeNode, expanded::Bool)
    node.expanded = expanded
    for child in node.children
        _set_expanded_all!(child, expanded)
    end
end

function _make_detail_lines(node::ExploreNode)
    lines = String[]
    push!(lines, "  $(node.name)")
    push!(lines, "")
    push!(lines, "  Type:  $(node.type_str)")
    push!(lines, "  Size:  $(format_size(safe_size(node.raw_value)))")
    push!(lines, "")
    push!(lines, "  Value:")
    try
        io = IOBuffer()
        show(IOContext(io, :compact => false, :limit => true), "text/plain", node.raw_value)
        val_str = String(take!(io))
        val_lines = split(val_str, '\n')
        for (i, l) in enumerate(val_lines)
            i > 30 && (push!(lines, "    … ($(length(val_lines) - 30) more lines)"); break)
            push!(lines, "    $l")
        end
    catch
        push!(lines, "    $(node.value_str)")
    end
    push!(lines, "")
    return lines
end

function view(m::ExploreApp, f::Frame)
    buf = f.buffer
    area = f.area

    # ── Main layout: (tabs?) 
    if m.tab_available
        main_rows = split_layout(Layout(Vertical, [Fixed(1), Fill(), Fixed(1)]), area)
        length(main_rows) < 3 && return
        render(m.tabs, main_rows[1], buf)
        body_area = main_rows[2]
        status_area = main_rows[3]
    else
        main_rows = split_layout(Layout(Vertical, [Fill(), Fixed(1)]), area)
        length(main_rows) < 2 && return
        body_area = main_rows[1]
        status_area = main_rows[2]
    end

    if m.show_table && m.table !== nothing
        render(m.table, body_area, buf)
    else
        cols = split_layout(
            Layout(Horizontal, [Percent(65), Percent(35)]),
            body_area,
        )
        if length(cols) >= 2
            render(m.tree, cols[1], buf)
            render(m.detail_pane, cols[2], buf)
        else
            render(m.tree, body_area, buf)
        end
    end

    # ── Status bar ──
    left_spans = Span[]
    push!(left_spans, Span(" ↑↓", tstyle(:accent, bold=true)))
    push!(left_spans, Span(" nav ", tstyle(:text_dim)))
    push!(left_spans, Span(" • ", tstyle(:border)))
    push!(left_spans, Span("⏎", tstyle(:accent, bold=true)))
    push!(left_spans, Span(" open ", tstyle(:text_dim)))
    push!(left_spans, Span(" • ", tstyle(:border)))
    push!(left_spans, Span("e", tstyle(:accent, bold=true)))
    push!(left_spans, Span(" expand ", tstyle(:text_dim)))
    push!(left_spans, Span(" • ", tstyle(:border)))
    push!(left_spans, Span("c", tstyle(:accent, bold=true)))
    push!(left_spans, Span(" collapse ", tstyle(:text_dim)))

    if m.tab_available
        push!(left_spans, Span(" • ", tstyle(:border)))
        push!(left_spans, Span("⇥", tstyle(:success, bold=true)))
        push!(left_spans, Span(" view ", tstyle(:text_dim)))
    end

    if m.focus == :table
        push!(left_spans, Span(" • ", tstyle(:border)))
        push!(left_spans, Span("< >", tstyle(:accent, bold=true)))
        push!(left_spans, Span(" pan ", tstyle(:text_dim)))
        push!(left_spans, Span(" • ", tstyle(:border)))
        push!(left_spans, Span("shift+←→", tstyle(:accent, bold=true)))
        push!(left_spans, Span(" fast pan ", tstyle(:text_dim)))
    end

    right_spans = [
        Span("q", tstyle(:warning, bold=true)),
        Span(" quit ", tstyle(:text_dim)),
    ]
    render(StatusBar(; left=left_spans, right=right_spans,
            style=tstyle(:text_dim)), status_area, buf)
end
