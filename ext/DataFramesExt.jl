"""
    DataFramesExt — Extension for DataFrame support in Explore.jl

When DataFrames.jl is loaded, `explore(df::DataFrame)` automatically opens
a sortable, filterable table view using Tachikoma's PagedDataTable.
"""
module DataFramesExt

using Explore
using DataFrames

function Explore.explore(df::DataFrame, name::String="DataFrame ($(nrow(df))×$(ncol(df)))")
    Explore.launch_tui(df, name)
end

Explore.compact_repr(df::DataFrame) = "$(nrow(df)) rows × $(ncol(df)) columns"
Explore.type_label(::DataFrame) = "DataFrame"
Explore.is_explorable(::DataFrame) = true

# Build children for DataFrame: each column becomes a child node
function Explore._build_children(df::DataFrame, depth, max_depth, seen)
    nodes = Explore.ExploreNode[]
    for col_name in names(df)
        col = df[!, col_name]
        T = eltype(col)
        n_missing = count(ismissing, col)
        miss_info = n_missing > 0 ? ", $n_missing missing" : ""

        push!(nodes, Explore.ExploreNode(;
            name=string(col_name),
            type_str=string(T),
            value_str="$(length(col)) values$miss_info",
            is_expandable=false,
            raw_value=col,
        ))
    end
    return nodes
end

end # module DataFramesExt
