using Test
using Explore
using Tachikoma

@testset "Explore.jl" begin
    @testset "Introspection — format_size" begin
        @test Explore.format_size(0) == "0 B"
        @test Explore.format_size(512) == "512 B"
        @test Explore.format_size(1024) == "1.0 KB"
        @test Explore.format_size(1536) == "1.5 KB"
        @test Explore.format_size(1048576) == "1.0 MB"
        @test Explore.format_size(1073741824) == "1.0 GB"
    end

    @testset "Introspection — compact_repr" begin
        @test Explore.compact_repr(42) == "42"
        @test Explore.compact_repr("hello") == "\"hello\""
        @test Explore.compact_repr(:foo) == ":foo"
        @test Explore.compact_repr(nothing) == "nothing"
        @test Explore.compact_repr(missing) == "missing"
        @test occursin("3", Explore.compact_repr([1, 2, 3]))  # size info
    end

    @testset "Introspection — struct exploration" begin
        struct Inner
            x::Int
            y::Float64
        end
        struct Outer
            name::String
            inner::Inner
            data::Vector{Int}
        end

        obj = Outer("test", Inner(1, 2.0), [10, 20, 30])
        node = Explore.introspect(obj, "obj")

        @test node.name == "obj"
        @test node.is_expandable
        @test length(node.children) == 3
        @test node.children[1].name == "name"
        @test node.children[2].name == "inner"
        @test node.children[2].is_expandable  # inner struct should be expandable
        @test length(node.children[2].children) == 2  # x and y
        @test node.children[3].name == "data"
    end

    @testset "Introspection — dict exploration" begin
        d = Dict("a" => 1, "b" => Dict("c" => 3), "d" => [1, 2, 3])
        node = Explore.introspect(d, "mydict")

        @test node.is_expandable
        @test length(node.children) == 3
        # Children should be sorted by key
        @test node.children[1].name == "a"
        @test node.children[2].name == "b"
        @test node.children[2].is_expandable  # nested dict
    end

    @testset "Introspection — cycle detection" begin
        d = Dict{String, Any}("self" => nothing)
        d["self"] = d  # circular reference
        node = Explore.introspect(d, "circular")

        @test node.is_expandable
        # The self-referencing child should not be infinitely deep
        self_child = first(c for c in node.children if c.name == "self")
        @test occursin("circular", self_child.value_str)
    end

    @testset "Introspection — module exploration" begin
        # Create some test data in a temporary module
        m = Module(:TestMod)
        Core.eval(m, :(x = 42))
        Core.eval(m, :(name = "hello"))

        vars = Explore._module_variables(m)
        @test length(vars) >= 2
        var_names = [v[1] for v in vars]
        @test :x ∈ var_names
        @test :name ∈ var_names
    end

    @testset "Introspection — named tuple" begin
        nt = (a=1, b="two", c=(x=10, y=20))
        node = Explore.introspect(nt, "nt")

        @test node.is_expandable
        @test length(node.children) == 3
        @test node.children[1].name == "a"
        @test node.children[3].is_expandable  # nested named tuple
    end

    @testset "TreeNode conversion" begin
        inner = Explore.ExploreNode(; name="x", type_str="Int64", value_str="42")
        outer = Explore.ExploreNode(;
            name="obj", type_str="MyStruct", value_str="",
            is_expandable=true, children=[inner]
        )
        node_map = IdDict{Tachikoma.TreeNode,Explore.ExploreNode}()
        tn = Explore.to_tree_node(outer, node_map)
        @test tn isa Tachikoma.TreeNode
    end

    @testset "DataFrames Extension" begin
        using DataFrames
        df = DataFrame(a=[1, 2], b=["x", "y"])
        # Testing if it evaluates without errors when _make_paged_table is called
        @test Explore._is_tableable(df) == true
        pdt = Explore._make_paged_table(df)
        @test pdt !== nothing
    end
end
