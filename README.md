# Explore.jl

Interactive Julia variable browser — basically, a more powerful `varinfo()`. Built using [Tachikoma.jl](https://github.com/kahliburke/Tachikoma.jl).

**Tree view** — browse workspace variables, structs, dicts, and named tuples with a detail pane:

![Tree view](screenshots/screenshot1.png)

**Table view** — sortable, filterable, paginated DataFrame browser:

![Table view](screenshots/screenshot2.png)

## Features

- **Workspace browser** — `explore()` shows all variables in `Main` with types, sizes, and values
- **Nested structs** — expand any struct, dict, named tuple, or array to inspect fields recursively
- **DataFrame table view** — sortable, filterable, paginated table (with DataFrames.jl)
- **Search/filter** — press `/` to filter the table view

## Installation

```julia
using Pkg
Pkg.add(url="https://github.com/igmmgi/Explore.jl.git")
```

## Usage

```julia
using Explore

# Browse all workspace variables (enhanced varinfo)
explore()

# Browse a specific object
explore(my_struct)
explore(my_dict)
explore(my_named_tuple)

# DataFrame table view (requires DataFrames.jl)
using DataFrames
df = DataFrame(name=["Alice", "Bob"], score=[95, 82])
explore(df)
```

## Keyboard Controls

| Key | Action |
|---|---|
| `↑` / `↓` or `k` / `j` | Navigate tree / table |
| `Enter` | Expand/collapse selected node |
| `e` / `c` | Expand/collapse all nodes |
| `Tab` | Switch between Tree / Table view |
| `←` / `→` or `h` / `l` | Pan table columns |
| `Shift`+`←`/`→` | Fast pan table columns |
| `/` | Open search filter |
| `Esc` | Close search / quit |
| `q` | Quit |

## Architecture

```
src/
├── Explore.jl       # Main module, public API
├── introspect.jl    # Core introspection engine (ExploreNode trees)
└── tui_app.jl       # Tachikoma TUI (Model/update!/view)
ext/
└── DataFramesExt.jl # DataFrame-specific introspection + table view
```

## Dependencies

- [Tachikoma.jl](https://github.com/kahliburke/Tachikoma.jl) — TUI framework
- [Tables.jl](https://github.com/JuliaData/Tables.jl) — table interface
- [DataFrames.jl](https://github.com/JuliaData/DataFrames.jl) *(optional)* — DataFrame support

## License

MIT
