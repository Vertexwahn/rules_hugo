# `rules_hugo`


> **Note:** This is the actively maintained repository for `rules_hugo` and the official source for releases published to the [Bazel Central Registry (BCR)](https://bazel.build). It continues the work originally started in [`stackb/rules_hugo`](https://github.com/stackb/rules_hugo) (forked at commit `294a8ec626a394011d35397108c930be631ab9fa`), adding Bzlmod support, Dart Sass integration, and Bazel 9 compatibility.

<table><tr>
<td><img src="https://raw.githubusercontent.com/bazelbuild/bazel-blog/master/images/bazel-icon.svg" height="120"/></td>
<td><img src="https://raw.githubusercontent.com/gohugoio/hugoDocs/master/static/img/hugo-logo.png" height="120"/></td>
</tr><tr>
<td>Rules</td>
<td>Hugo</td>
</tr></table>

[Bazel](https://bazel.build) rules for building static websites with [Hugo](https://gohugo.io).

## Module Extension

|               Name   |  Description |
| -------------------: | :----------- |
| [hugo](#usage) | Download the Hugo binary (`hugo.download`) and Dart Sass (`hugo.dart_sass`). |

## Build Rules

|               Name   |  Description |
| -------------------: | :----------- |
| [hugo_site](#declare-a-hugo_site) | Declare a hugo site. |
| [hugo_theme](#declare-a-hugo_site) | Declare a hugo theme. |
| [hugo_serve](#previewing-the-site) | Run a local development server. |

## Usage

Add the module and the Hugo binary repository to your `MODULE.bazel`:

```python
bazel_dep(name = "rules_hugo", version = "0.2.0")

hugo = use_extension("@rules_hugo//hugo:extensions.bzl", "hugo")
hugo.download(
    sha256_values = {
        "hugo_darwin_universal": "9f8f04029d30596d1e19be57725083de20b1b8ad33fffe7e4bd451f9eabfb541",
        "hugo_linux_amd64": "c3367adda12042c316a01adcb5da05ad2bc1780bc8d0edb75ee825123e66146d",
        "hugo_linux_arm64": "73f768677d129de3e6409782d68126cc747f77ed9c4814eb3ab5dd8d499492ea",
        "hugo_windows_amd64": "caada25233ec41c7638f8359d67b2b419f57893752975dedfc3753f4dbaaf9ed",
        "hugo_windows_arm64": "a889bc64e2d860978904c75938b42dc4152e61dc9fb82f89afa6f7d8afe9ca86",
    },
    version = "0.174.0",
)
hugo.dart_sass(
    name = "dart_sass",
    sha256_values = {
        "dart_sass_linux_arm64": "1c7a587c81467e8f7551d71e5d62845b53270033c5cc3d36aa8fa07330a5d2a9",
        "dart_sass_linux_x64": "32d2eb5b83cbc180fce9657ff3c57401a9006c59eccfe0bfdde0aa755a66d42f",
        "dart_sass_macos_arm64": "95b1bbb13f0b38ba8aacefae45ef23f11271231d24fb57b1593c9e2adf65481c",
        "dart_sass_macos_x64": "8822d1f3715d84126a6adfe7053559a64e69687bb6e1b5da0d7f854b0c6ba2fa",
        "dart_sass_windows_arm64": "dbf45de59a696d6a741f8edf25ec5e55fb49c1db8b24e64a42dd72976337fa9c",
        "dart_sass_windows_x64": "8c9f35ac5a82090b36df59d3f411fe4403ce04332dff5abbfc633c91b5e3fe13",
    },
    version = "1.108.2",
)
use_repo(hugo, "dart_sass", "hugo")
```

The Hugo checksum keys are `<binary>_<os>_<arch>` (`hugo_extended_...` when
`extended = True`, which Hugo 0.170+ no longer needs); the Dart Sass keys are
`dart_sass_<linux|macos|windows>_<x64|arm64>`. Only the host platform's entry is
needed. OS and architecture are detected automatically.

The rules are hermetic: Hugo and [Dart Sass](https://gohugo.io/functions/css/sass/#dart-sass)
(required by Hugo 0.170+ for themes that compile SCSS) are both
downloaded and checksum-verified by Bazel. `hugo_site` and `hugo_serve` put the
fetched `sass` on the `PATH` themselves, so nothing needs to be installed on the host.
Both rules use `@dart_sass//:files` by default; override it with the `dart_sass`
attribute. `hugo_site` builds from a fresh copy of its declared inputs and keeps
Hugo's cache in a temporary directory, so builds don't depend on stale outputs of
earlier builds (e.g. deleted pages) or the host's `resources/_gen` or cache directories.

Then load the rules from `@rules_hugo//hugo:rules.bzl` as shown below.

### Add a theme

Themes can be checked into your repository or fetched with `http_archive` via
`use_repo_rule` in `MODULE.bazel`:

```python
http_archive = use_repo_rule("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")

http_archive(
    name = "com_github_thegeeklab_hugo_geekdoc",
    url = "https://github.com/thegeeklab/hugo-geekdoc/releases/download/v0.34.2/hugo-geekdoc.tar.gz",
    sha256 = "7fdd57f7d4450325a778629021c0fff5531dc8475de6c4ec70ab07e9484d400e",
    build_file_content = """
filegroup(
    name = "files",
    srcs = glob(["**"]),
    visibility = ["//visibility:public"],
)
""",
)
```

Local changes to a fetched theme can be kept as patch files via the `patches`
and `patch_strip` attributes of `http_archive` instead of editing a copy.

### Declare a hugo_site

```python
load("@rules_hugo//hugo:rules.bzl", "hugo_serve", "hugo_site", "hugo_theme")

hugo_theme(
    name = "hugo_theme_geekdoc",
    theme_name = "hugo-geekdoc",
    srcs = [
        "@com_github_thegeeklab_hugo_geekdoc//:files",
    ],
)

# A theme that is part of the repository works the same way:
# hugo_theme(name = "hugo_book", theme_name = "hugo-book", srcs = glob(["themes/hugo-book/**"]))

# Note, here we are using the config_dir attribute to support multi-lingual configurations.
hugo_site(
    name = "site_complex",
    config_dir = glob(["config/**"]),
    content = glob(["content/**"]),
    data = glob(["data/**"]),
    quiet = False,
    theme = ":hugo_theme_geekdoc",
)

# Run local development server
hugo_serve(
    name = "serve",
    dep = [":site_complex"],
)
```

`hugo_site` also accepts `config` (a single `hugo.toml`/`yaml`/`json` file),
`archetypes`, `static`, `images`, `layouts`, `assets`, `i18n`, `base_url`,
`build_drafts`, and `themes` (several themes, referenced from the Hugo config).

### Previewing the site

Execute the following command:

```shell
bazel run //site_complex:serve
```

Then open your browser: [here](http://localhost:1313)

For live updates while editing workspace files, point `hugo_serve` at the
site's workspace-relative source directory. This runs Hugo against the real
files instead of a staged build output:

```python
hugo_serve(
    name = "serve",
    source_dir = "path/to/site",
)
```

`bazel run //path/to/site:serve` then watches changes and rebuilds the preview.
The existing `dep` mode remains available for serving a staged site.

If the themes are not checked into the site's `themes/` directory (e.g. they are
fetched with `http_archive`), pass the `hugo_theme` targets via `themes`.
`hugo_serve` stages them and points Hugo at them with `--themesDir`:

```python
hugo_serve(
    name = "serve",
    source_dir = "path/to/site",
    themes = [":hugo_theme_geekdoc"],
)
```

On Windows, `hugo_serve` generates a batch file instead of a Bash script, so
`bazel run` can start it directly. It works with and without `--enable_runfiles`.


### Build the site

The `hugo_site` target emits the output in the `bazel-bin` directory.

```sh
$ bazel build :site_complex
[...]
Target //:site_complex up-to-date:
  bazel-bin/site_complex
[...]
```
```sh
$ tree bazel-bin/site_complex
bazel-bin/site_complex
├── 404.html
├── about
│   └── index.html
[...]
```

To package the output, use `pkg_tar` from `rules_pkg`:

```python
load("@rules_pkg//pkg:tar.bzl", "pkg_tar")

pkg_tar(
    name = "site_complex_tar",
    srcs = [":site_complex"],
)
```

```sh
$ bazel build :site_complex_tar
[...]
Target //:site_complex_tar up-to-date:
  bazel-bin/site_complex_tar.tar
```

## Releasing

Pushing a version tag such as `0.2.0` runs the release workflow, builds the
test targets, creates a GitHub Release, and then opens a draft pull request to
the [Bazel Central Registry](https://github.com/bazelbuild/bazel-central-registry).
The BCR presubmit configuration is in `.bcr/presubmit.yml`.

Configure the `BCR_PUBLISH_TOKEN` Actions secret with a classic GitHub personal
access token that has `repo` and `workflow` permissions. The publish workflow uses
the `Vertexwahn/bazel-central-registry` fork and can be rerun manually from Actions
with the release tag if BCR publishing needs to be retried.

## End

See source code for details about additional rule attributes / parameters.
