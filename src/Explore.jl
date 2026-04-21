"""
    Explore.jl — Interactive Julia data browser

A TUI-based variable explorer and data browser for Julia. Provides:
- `explore()` — browse all variables in the current module (enhanced `varinfo()`)
- `explore(x)` — drill into any object: structs, dicts, arrays, named tuples
- `explore(df)` — view DataFrames in a sortable, filterable table (requires DataFrames.jl)

Built on Tachikoma.jl for a nicer terminal UI experience.
"""
module Explore

using Tachikoma
@tachikoma_app
using Tachikoma.Paged
using Tables
using PrecompileTools

include("introspect.jl")
include("tui_app.jl")

@compile_workload begin
    struct _PrecompStruct
        x::Int
        name::String
    end
    _data = (
        num = 42,
        str = "hello",
        arr = [1, 2, 3],
        dict = Dict("a" => 1),
        nt = (x=1, y=2),
        obj = _PrecompStruct(1, "test"),
    )
    node = introspect(_data, "workload")
    node_map = IdDict{TreeNode,ExploreNode}()
    to_tree_node(node, node_map)

    # Detail pane (show + safe_size)
    _make_detail_lines(node)
    for c in node.children
        _make_detail_lines(c)
    end

    # Table checks
    _is_tableable(_data)
    _is_tableable([1, 2, 3])

    # Module browsing path
    _module_variables(Explore)
    introspect(Explore, "Explore")

    # Full UI State precompilation (simulates start and interaction without blocking)
    model = build_app_model(_data, "workload")
    update!(model, Tachikoma.KeyEvent(:down))
    update!(model, Tachikoma.KeyEvent(:enter))
    update!(model, Tachikoma.KeyEvent(:tab))
    update!(model, Tachikoma.KeyEvent(:char, 'e'))
    update!(model, Tachikoma.KeyEvent(:char, 'c'))
    update!(model, Tachikoma.KeyEvent(:char, 'q'))
    
    # Render view manually to a dummy frame
    buf = Tachikoma.Buffer(Tachikoma.Rect(1, 1, 80, 24))
    frame = Tachikoma.Frame(buf, Tachikoma.Rect(1, 1, 80, 24), Tachikoma.GraphicsRegion[], Tuple{Int,Int,Matrix{Tachikoma.ColorRGBA}}[])
    view(model, frame)
end

# Explicitly precompile the Tachikoma loop signatures that we can't run in workload
precompile(Tachikoma.app, (ExploreApp,))
precompile(Tachikoma.Terminal, ())

# single public function
export explore

"""
    explore(x, name::String="")

Open an interactive TUI browser for any Julia object. Structs, dicts, arrays,
named tuples, and modules are displayed as navigable trees. DataFrames (when
loaded) are shown in a sortable, filterable table.

# Examples
```julia
explore(my_struct)   # browse a struct's fields
explore(my_dict)     # browse a dict's keys/values
explore(Main)        # browse workspace variables (like varinfo++)
explore()            # shorthand for explore(Main)
```
"""
function explore(x, name::String="")
    label = isempty(name) ? _auto_name(x) : name
    launch_tui(x, label)
end

"""
    explore()

Browse all variables in `Main` — an enhanced, interactive `varinfo()`.
"""
explore() = explore(Main, "Main")

"""
    explore(m::Module)

Browse all variables in module `m`.
"""
explore(m::Module) = explore(m, string(m))

function _auto_name(x)
    T = typeof(x)
    if T <: AbstractDict
        return "Dict ($(length(x)) entries)"
    elseif T <: AbstractArray
        return "Array $(size(x))"
    else
        return string(nameof(T))
    end
end

end # module Explore
