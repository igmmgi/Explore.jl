"""
    ExploreNode

A node in the exploration tree. Represents one "slot" of data that can be
displayed and optionally drilled into.

Fields:
- `name::String` — display label (field name, dict key, index, etc.)
- `type_str::String` — human-readable type string
- `value_str::String` — compact string representation of the value
- `children::Vector{ExploreNode}` — child nodes (empty for leaves)
- `is_expandable::Bool` — whether this node can be expanded
- `raw_value::Any` — reference to the actual Julia object
"""
@kwdef struct ExploreNode
    name::String = ""
    type_str::String = ""
    value_str::String = ""
    children::Vector{ExploreNode} = ExploreNode[]
    is_expandable::Bool = false
    raw_value::Any = nothing
end

const _LAZY_SENTINEL = "⋯"

# ─── Size formatting ──────────────────────────────────────────────────
"""Format byte count as human-readable string."""
function format_size(bytes::Integer)
    bytes < 0 && return "?"
    bytes < 1024 && return "$(bytes) B"
    kb = bytes / 1024
    kb < 1024 && return "$(round(kb; digits=1)) KB"
    mb = kb / 1024
    mb < 1024 && return "$(round(mb; digits=1)) MB"
    gb = mb / 1024
    return "$(round(gb; digits=2)) GB"
end

"""Object size."""
function safe_size(x)::Int
    # Skip some types
    x isa Module && return -1
    x isa Function && return -1
    x isa Type && return -1

    x isa AbstractString && return sizeof(x)
    if x isa AbstractArray && isbitstype(eltype(x))
        return sizeof(x)
    end

    try
        Base.summarysize(x)
    catch
        -1
    end
end

"""Compact string."""
function compact_repr(x)
    try
        io = IOBuffer()
        show(IOContext(io, :compact => true, :limit => true), x)
        s = String(take!(io))
        s = replace(s, "\n" => " ", "\r" => "")
        length(s) > 80 ? first(s, 79) * "…" : s
    catch e
        "<error: $(sprint(showerror, e))>"
    end
end

function compact_repr(x::AbstractString)
    s = repr(x)
    length(s) > 80 ? first(s, 79) * "…" : s
end

function compact_repr(x::AbstractArray)
    s = join(size(x), "×")
    T = eltype(x)
    "$s $T"
end

function compact_repr(x::AbstractDict)
    n = length(x)
    K = keytype(x)
    V = valtype(x)
    "$n entries ($K => $V)"
end

"""Human-readable string."""
function type_label(x)
    T = typeof(x)
    s = string(T)
    length(s) > 60 && return string(nameof(T)) * "{…}"
    return s
end

"""Expandable?"""
function is_explorable(x)
    # Specific container types
    x isa AbstractDict && return true
    x isa NamedTuple && return true
    x isa Tuple && return length(x) > 0
    x isa Module && return true
    x isa AbstractArray && return _array_explorable(x)
    return _is_struct_like(x)
end

"""Arrays are explorable if elements are not plain numbers/strings."""
function _array_explorable(x::AbstractArray)
    ET = eltype(x)
    ET <: Number && return false
    ET <: AbstractString && return false
    return true
end

"""Check if a value is a user-defined struct (has fields worth inspecting)."""
function _is_struct_like(x)
    T = typeof(x)
    # Skip primitives 
    T <: Union{Number,AbstractString,Symbol,AbstractChar,Regex,Nothing,Missing,Type,Function,Enum} && return false
    return fieldcount(T) > 0
end


"""
    introspect(x, name; depth=0, max_depth=2, seen=Set())

Build an `ExploreNode` tree for object `x`. Handles cycle detection
via the `seen` set of object ids (tracking the current ancestor path).
Nodes beyond `max_depth` get a placeholder child and are loaded lazily
on expansion.
"""
function introspect(x, name::String=""; depth::Int=0, max_depth::Int=2, seen::Set{UInt64}=Set{UInt64}())
    if ismutable(x)
        oid = objectid(x)
        if oid ∈ seen
            return ExploreNode(;
                name,
                type_str=type_label(x),
                value_str="⟲ circular reference",
                is_expandable=false,
                raw_value=x,
            )
        end
        push!(seen, oid)
    end

    explorable = is_explorable(x)
    within_limit = depth < max_depth && explorable
    children = within_limit ? _build_children(x, depth, max_depth, seen) : ExploreNode[]

    # At depth limit but still explorable → placeholder for lazy loading
    if !within_limit && explorable
        children = [ExploreNode(; name=_LAZY_SENTINEL)]
    end

    # Remove from seen so sibling branches can encounter the same object.
    # This ensures only true ancestor cycles are flagged, not shared refs.
    if ismutable(x)
        delete!(seen, objectid(x))
    end

    return ExploreNode(;
        name,
        type_str=type_label(x),
        value_str=compact_repr(x),
        children,
        is_expandable=!isempty(children),
        raw_value=x,
    )
end


function _build_children(x::Module, depth, max_depth, seen)
    nodes = ExploreNode[]
    mod_names = _module_variables(x)
    for (n, val) in mod_names
        push!(nodes, introspect(val, string(n); depth=depth + 1, max_depth, seen))
    end
    sort!(nodes; by=n -> lowercase(n.name))
    return nodes
end

function _build_children(x::AbstractDict, depth, max_depth, seen)
    nodes = ExploreNode[]
    ks = try
        collect(keys(x))
    catch
        return nodes
    end

    try
        sort!(ks)
    catch
    end

    max_items = 1000
    for (i, k) in enumerate(ks)
        i > max_items && break
        val = try
            x[k]
        catch
            nothing
        end
        push!(nodes, introspect(val, string(k); depth=depth + 1, max_depth, seen))
    end
    return nodes
end

function _build_children(x::NamedTuple, depth, max_depth, seen)
    nodes = ExploreNode[]
    for k in keys(x)
        push!(nodes, introspect(x[k], string(k); depth=depth + 1, max_depth, seen))
    end
    return nodes
end

function _build_children(x::Tuple, depth, max_depth, seen)
    nodes = ExploreNode[]
    for (i, v) in enumerate(x)
        push!(nodes, introspect(v, "[$i]"; depth=depth + 1, max_depth, seen))
    end
    return nodes
end

function _build_children(x::AbstractArray, depth, max_depth, seen)
    nodes = ExploreNode[]
    max_items = 200
    for (i, v) in enumerate(x)
        i > max_items && break
        idx_str = ndims(x) == 1 ? "[$i]" : "[$(join(Tuple(CartesianIndices(x)[i]), ", "))]"
        push!(nodes, introspect(v, idx_str; depth=depth + 1, max_depth, seen))
    end
    n_total = try
        length(x)
    catch
        nothing
    end
    if n_total !== nothing && n_total > max_items
        push!(nodes, ExploreNode(; name="… $(n_total - max_items) more items", type_str="", value_str=""))
    end
    return nodes
end

function _build_children(x, depth, max_depth, seen)
    nodes = ExploreNode[]
    T = typeof(x)
    for fname in fieldnames(T)
        val = try
            getfield(x, fname)
        catch
            nothing
        end
        push!(nodes, introspect(val, string(fname); depth=depth + 1, max_depth, seen))
    end
    return nodes
end


"""
    _module_variables(mod::Module)

Return a vector of `(name, value)` pairs for all user-relevant bindings
in `mod`, filtering out internal/compiler artifacts.
"""
function _module_variables(mod::Module)
    result = Pair{Symbol,Any}[]
    for n in names(mod; all=true, imported=true)
        # Skip the module itself
        n == nameof(mod) && continue

        # Skip compiler-generated names
        startswith(string(n), '#') && continue

        val = try
            getfield(mod, n)
        catch
            continue
        end

        # Skip modules, types, and functions for the variable browser
        # (they're not "data" in the varinfo sense)
        val isa Module && continue
        val isa Function && continue
        val isa Type && continue

        push!(result, n => val)
    end
    return result
end


"""
Convert an `ExploreNode` into a Tachikoma `TreeNode` for the TreeView widget.
"""
function to_tree_node(en::ExploreNode, node_map::IdDict{TreeNode,ExploreNode}; depth::Int=0)
    # Build a clean, readable label
    label = if isempty(en.type_str)
        en.name
    elseif !isempty(en.name) && !en.is_expandable
        val_part = !isempty(en.value_str) ? "  =  $(en.value_str)" : ""
        "$(en.name)  ::  $(en.type_str)$val_part"
    elseif !isempty(en.name) && en.is_expandable
        summary = !isempty(en.value_str) ? "    $(en.value_str)" : ""
        "$(en.name)  ::  $(en.type_str)$summary"
    else
        en.type_str
    end

    if en.is_expandable && !isempty(en.children)
        child_nodes = [to_tree_node(c, node_map; depth=depth + 1) for c in en.children]
        node = TreeNode(label, child_nodes)
        # Start root and first level expanded
        node.expanded = depth < 1
        node_map[node] = en
        return node
    else
        node = TreeNode(label)
        node_map[node] = en
        return node
    end
end
