load("//hugo:internal/hugo_theme.bzl", "HugoThemeInfo")

def relative_path(src, dirname):
    """Given a src File and a directory it's under, return the relative path.

    Args:
        src: File(path/to/site/content/docs/example1.md)
        dirname: string("content")

    Returns:
        string
    """

    # Find the last path segment that matches the given dirname, and return that
    # substring.
    if src.short_path.startswith("/"):
        i = src.short_path.rfind("/%s/" % dirname)
        if i == -1:
            fail("failed to get relative path: couldn't find %s in %s" % (dirname, src.short_path))
        return src.short_path[i + 1:]

    i = src.short_path.rfind("%s/" % dirname)
    if i == -1:
        fail("failed to get relative path: couldn't find %s in %s" % (dirname, src.short_path))
    return src.short_path[i:]

def copy_to_dir(ctx, srcs, dirname):
    outs = []
    for i in srcs:
        if i.is_source:
            o = ctx.actions.declare_file(relative_path(i, dirname))
            ctx.actions.run_shell(
                inputs = [i],
                outputs = [o],
                command = 'cp -r -L "$1" "$2"',
                arguments = [i.path, o.path],
            )
            outs.append(o)
        else:
            outs.append(i)
    return outs

_BUILD_SCRIPT = """set -eu
export PATH="$PWD/$1:$PATH"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# Hugo runs unsandboxed and would also see stale files that earlier builds left in
# the output tree (e.g. deleted pages), so it builds from a copy of the inputs.
tar -h -cf - -T "$2" | tar -xf - -C "$work"
source="$work/$3"
destination="$PWD/$4"
shift 4
"$@" --source "$source" --destination "$destination" --cacheDir "$work/.hugo_cache"
"""

_STAGE_THEMES_SCRIPT = """set -eu
out="$1"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
tar -h -cf - -T "$2" | tar -xf - -C "$work"
shift 2
while [ "$#" -gt 0 ]; do
  mkdir -p "$out/$2"
  cp -R "$work/$1/." "$out/$2/"
  shift 2
done
"""

def _sass_file(sass_files):
    for f in sass_files:
        if f.basename in ("sass", "sass.bat"):
            return f
    fail("dart_sass does not contain a sass executable")

def _sass_dir(sass_files):
    return _sass_file(sass_files).dirname

def _theme_file_path(theme, f):
    """Returns the path of a theme file relative to the theme's root directory."""
    path_list = f.short_path.split("/")
    if f.short_path.startswith("../"):
        return "/".join(path_list[2:])
    if f.short_path[len(theme.path):].startswith("/themes"):  # check if themes is the first dir after theme path
        index = path_list.index("themes")
        return "/".join(path_list[index + 2:])
    return f.short_path[len(theme.path):].lstrip("/")

def _copy_themes(ctx, themes, themes_dir):
    """Copies the files of the given themes to <themes_dir>/<theme name>/.

    Args:
        ctx: The rule context.
        themes: list of HugoThemeInfo.
        themes_dir: string, the target directory relative to the package.

    Returns:
        list of File
    """
    outs = []
    for theme in themes:
        for i in theme.files.to_list():
            o = ctx.actions.declare_file("/".join([themes_dir, theme.name, _theme_file_path(theme, i)]))
            ctx.actions.run_shell(
                inputs = [i],
                outputs = [o],
                command = 'cp -r -L "$1" "$2"',
                arguments = [i.path, o.path],
            )
            outs.append(o)
    return outs

def _stage_themes_dir(ctx, themes, dirname):
    """Copies the given themes into the new directory <dirname>/<theme name>/.

    The directory is a tree artifact, which Bazel clears before every run, so
    files removed from a theme don't linger in it.

    Args:
        ctx: The rule context.
        themes: list of HugoThemeInfo.
        dirname: string, the directory name relative to the package.

    Returns:
        File, the tree artifact.
    """
    out = ctx.actions.declare_directory(dirname)
    files = []
    roots = {}
    for theme in themes:
        for f in theme.files.to_list():
            files.append(f)
            roots[(f.path[:len(f.path) - len(_theme_file_path(theme, f))].rstrip("/"), theme.name)] = True
    manifest = ctx.actions.declare_file(dirname + ".files")
    ctx.actions.write(manifest, "".join([f.path + "\n" for f in files]))
    arguments = [out.path, manifest.path]
    for root, theme_name in roots:
        arguments += [root, theme_name]
    ctx.actions.run_shell(
        mnemonic = "HugoStageThemes",
        progress_message = "Staging hugo themes for %{label}",
        command = _STAGE_THEMES_SCRIPT,
        arguments = arguments,
        inputs = files + [manifest],
        outputs = [out],
    )
    return out

def _hugo_site_impl(ctx):
    hugo = ctx.executable.hugo
    hugo_inputs = []
    hugo_outputdir = ctx.actions.declare_directory(ctx.label.name)
    hugo_outputs = [hugo_outputdir]
    hugo_args = []

    if ctx.file.config == None and (ctx.files.config_dir == None or len(ctx.files.config_dir) == 0):
        fail("You must provide either a config file or a config_dir")

    # Copy the config file into place
    config_dir = ctx.files.config_dir

    if config_dir == None or len(config_dir) == 0:
        config_file = ctx.actions.declare_file(ctx.file.config.basename)

        ctx.actions.run_shell(
            inputs = [ctx.file.config],
            outputs = [config_file],
            command = 'cp -L "$1" "$2"',
            arguments = [ctx.file.config.path, config_file.path],
        )

        hugo_inputs.append(config_file)
        source_dir = config_file.dirname
    else:
        placeholder_file = ctx.actions.declare_file(".placeholder")
        ctx.actions.write(placeholder_file, "placeholder", is_executable = False)
        hugo_inputs.append(placeholder_file)

        #  placeholder_file.dirname + "/config/_default/config.yaml",
        source_dir = placeholder_file.dirname

    # Copy all the files over
    for name, srcs in {
        "archetypes": ctx.files.archetypes,
        "assets": ctx.files.assets,
        "content": ctx.files.content,
        "data": ctx.files.data,
        "i18n": ctx.files.i18n,
        "images": ctx.files.images,
        "layouts": ctx.files.layouts,
        "static": ctx.files.static,
        "config": ctx.files.config_dir,
    }.items():
        hugo_inputs += copy_to_dir(ctx, srcs, name)

    # Copy the themes
    themes = []
    if ctx.attr.theme:
        theme = ctx.attr.theme[HugoThemeInfo]
        themes.append(theme)
        hugo_args += ["--theme", theme.name]
    for theme_target in ctx.attr.themes:
        themes.append(theme_target[HugoThemeInfo])

    hugo_inputs += _copy_themes(ctx, themes, "themes")

    # Prepare hugo command
    if ctx.attr.quiet:
        hugo_args.append("--quiet")
    if ctx.attr.verbose:
        hugo_args += ["--logLevel", "debug"]
    if ctx.attr.base_url:
        hugo_args += ["--baseURL", ctx.attr.base_url]
    if ctx.attr.build_drafts:
        hugo_args += ["--buildDrafts"]

    # Hugo finds Dart Sass through PATH, so the hermetic copy is put first for this
    # action only. A fresh cache directory keeps results from earlier builds
    # (which could hide a missing transpiler) out of the picture.
    inputs_list = ctx.actions.declare_file(ctx.label.name + ".files")
    ctx.actions.write(inputs_list, "".join([f.path + "\n" for f in hugo_inputs]))
    ctx.actions.run_shell(
        mnemonic = "GoHugo",
        progress_message = "Generating hugo site",
        command = _BUILD_SCRIPT,
        arguments = [_sass_dir(ctx.files.dart_sass), inputs_list.path, source_dir, hugo_outputdir.path, hugo.path] + hugo_args,
        inputs = hugo_inputs + ctx.files.dart_sass + [inputs_list],
        outputs = hugo_outputs,
        tools = [hugo],
        execution_requirements = {
            "no-sandbox": "1",
        },
    )

    files = depset([hugo_outputdir])
    runfiles = ctx.runfiles(files = [hugo_outputdir] + hugo_inputs)

    return [DefaultInfo(
        files = files,
        runfiles = runfiles,
    )]

hugo_site = rule(
    attrs = {
        # Hugo config file
        "config": attr.label(
            allow_single_file = [
                ".toml",
                ".yaml",
                ".yml",
                ".json",
            ],
        ),
        # For use of config directories
        "config_dir": attr.label_list(
            allow_files = True,
        ),
        # Files to be included in the content/ subdir
        "content": attr.label_list(
            allow_files = True,
            mandatory = True,
        ),
        # Files to be included in the archetypes/ subdir
        "archetypes": attr.label_list(
            allow_files = True,
        ),
        # Files to be included in the static/ subdir
        "static": attr.label_list(
            allow_files = True,
        ),
        # Files to be included in the images/ subdir
        "images": attr.label_list(
            allow_files = True,
        ),
        # Files to be included in the layouts/ subdir
        "layouts": attr.label_list(
            allow_files = True,
        ),
        # Files to be included in the assets/ subdir
        "assets": attr.label_list(
            allow_files = True,
        ),
        # Files to be included in the data/ subdir
        "data": attr.label_list(
            allow_files = True,
        ),
        # Files to be included in the i18n/ subdir
        "i18n": attr.label_list(
            allow_files = True,
        ),
        # The hugo executable
        "hugo": attr.label(
            default = "@hugo//:hugo",
            allow_files = True,
            executable = True,
            cfg = "exec",
        ),
        # Dart Sass, needed by themes that compile SCSS
        "dart_sass": attr.label(
            default = "@dart_sass//:files",
            allow_files = True,
        ),
        # Optionally set the base_url as a hugo argument
        "base_url": attr.string(),
        "theme": attr.label(
            providers = [HugoThemeInfo],
        ),
        # Additional themes used by Hugo's config theme list.
        "themes": attr.label_list(
            providers = [HugoThemeInfo],
        ),
        # Emit quietly
        "quiet": attr.bool(
            default = True,
        ),
        # Emit verbose
        "verbose": attr.bool(
            default = False,
        ),
        # Build content marked as draft
        "build_drafts": attr.bool(
            default = False,
        ),
    },
    implementation = _hugo_site_impl,
)

_SERVE_SCRIPT_PREFIX = """#!/bin/bash
DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

trap exit_gracefully SIGINT
function exit_gracefully() {
    exit 0;
}

"""
_SERVE_SCRIPT_TEMPLATE = """{source_check}export PATH="$PWD/$(dirname {sass_bin}):$PATH"
{hugo_bin} serve -s {source_dir} {args} "$@"
"""

# Windows cannot execute the bash script, so a batch file is generated instead.
# Hugo and Dart Sass are looked up in the runfiles tree and, when runfiles are
# disabled (the Windows default), in the runfiles manifest.
_WINDOWS_SERVE_SCRIPT_TEMPLATE = """@echo off
setlocal
{source_check}set "HUGO=%~f0.runfiles\\{hugo_runfiles_path}"
if not exist "%HUGO%" if exist "%~f0.runfiles_manifest" (
  for /f "usebackq tokens=1,*" %%a in ("%~f0.runfiles_manifest") do (
    if "%%a"=="{hugo_rlocation_path}" set "HUGO=%%b"
  )
)
set "HUGO=%HUGO:/=\\%"
if not exist "%HUGO%" (
  echo Could not find {hugo_rlocation_path} in the runfiles 1>&2
  exit /b 1
)
set "SASS=%~f0.runfiles\\{sass_runfiles_path}"
if not exist "%SASS%" if exist "%~f0.runfiles_manifest" (
  for /f "usebackq tokens=1,*" %%a in ("%~f0.runfiles_manifest") do (
    if "%%a"=="{sass_rlocation_path}" set "SASS=%%b"
  )
)
set "SASS=%SASS:/=\\%"
if not exist "%SASS%" (
  echo Could not find {sass_rlocation_path} in the runfiles 1>&2
  exit /b 1
)
for %%i in ("%SASS%") do set "PATH=%%~dpi;%PATH%"
"%HUGO%" serve -s {source_dir} {args} %*
"""

_WINDOWS_SOURCE_CHECK = """if not defined BUILD_WORKSPACE_DIRECTORY (
  echo Run this target with bazel run 1>&2
  exit /b 1
)
"""

def _rlocation_path(ctx, file):
    if file.short_path.startswith("../"):
        return file.short_path[len("../"):]
    return ctx.workspace_name + "/" + file.short_path

def _windows_serve_script(ctx, hugo, sass, hugo_args):
    if ctx.attr.source_dir:
        source_check = _WINDOWS_SOURCE_CHECK
        source_dir = '"%BUILD_WORKSPACE_DIRECTORY%/{}"'.format(ctx.attr.source_dir)
    else:
        source_check = ""

        # The trailing "." avoids a backslash escaping the closing quote.
        source_dir = '"%~dp0."'
    hugo_rlocation_path = _rlocation_path(ctx, hugo)
    sass_rlocation_path = _rlocation_path(ctx, sass)
    script_content = _WINDOWS_SERVE_SCRIPT_TEMPLATE.format(
        source_check = source_check,
        hugo_runfiles_path = hugo_rlocation_path.replace("/", "\\"),
        hugo_rlocation_path = hugo_rlocation_path,
        sass_runfiles_path = sass_rlocation_path.replace("/", "\\"),
        sass_rlocation_path = sass_rlocation_path,
        source_dir = source_dir,
        args = " ".join(hugo_args),
    )

    # Normalize first: a CRLF checkout of this file leaves "\r" in the template.
    return script_content.replace("\r\n", "\n").replace("\n", "\r\n")

def _hugo_serve_impl(ctx):
    """Runs Hugo against workspace sources for live development updates."""
    if not ctx.attr.source_dir and not ctx.attr.dep:
        fail("hugo_serve requires either source_dir or dep")

    hugo = ctx.executable.hugo
    hugo_args = []

    if ctx.attr.quiet:
        hugo_args.append("--quiet")
    if ctx.attr.verbose:
        hugo_args += ["--logLevel", "debug"]
    if ctx.attr.disable_fast_render:
        hugo_args.append("--disableFastRender")

    sass = _sass_file(ctx.files.dart_sass)
    executable_path = "./" + ctx.attr.hugo.files_to_run.executable.short_path

    runfiles = ctx.runfiles()
    runfiles = runfiles.merge(ctx.runfiles(files = [ctx.attr.hugo.files_to_run.executable] + ctx.files.dart_sass))

    for dep in ctx.attr.dep:
        runfiles = runfiles.merge(dep.default_runfiles).merge(dep.data_runfiles).merge(ctx.runfiles(files = dep.files.to_list()))

    # Themes are staged next to the script and passed via --themesDir, so a
    # source_dir site doesn't need a checked-in themes/ directory.
    themes_dir = ctx.label.name + "_themes"
    if ctx.attr.themes:
        staged_themes = _stage_themes_dir(ctx, [theme[HugoThemeInfo] for theme in ctx.attr.themes], themes_dir)
        runfiles = runfiles.merge(ctx.runfiles(files = [staged_themes]))

    is_windows = ctx.target_platform_has_constraint(
        ctx.attr._windows_constraint[platform_common.ConstraintValueInfo],
    )
    if is_windows:
        if ctx.attr.themes:
            hugo_args += ["--themesDir", '"%~dp0{}"'.format(themes_dir)]
        script = ctx.actions.declare_file("{}-serve.bat".format(ctx.label.name))
        script_content = _windows_serve_script(ctx, hugo, sass, hugo_args)
    else:
        if ctx.attr.themes:
            hugo_args += ["--themesDir", '"$DIR/{}"'.format(themes_dir)]
        script = ctx.actions.declare_file("{}-serve".format(ctx.label.name))
        if ctx.attr.source_dir:
            source_check = 'if [[ -z "${BUILD_WORKSPACE_DIRECTORY:-}" ]]; then echo "Run this target with bazel run" >&2; exit 1; fi\n'
            source_dir = '"$BUILD_WORKSPACE_DIRECTORY/{}/"'.format(ctx.attr.source_dir)
        else:
            source_check = ""
            source_dir = '"$DIR"'
        script_content = _SERVE_SCRIPT_PREFIX + _SERVE_SCRIPT_TEMPLATE.format(
            hugo_bin = executable_path,
            sass_bin = "./" + sass.short_path,
            source_check = source_check,
            source_dir = source_dir,
            args = " ".join(hugo_args),
        )
    ctx.actions.write(output = script, content = script_content, is_executable = True)

    return [DefaultInfo(executable = script, runfiles = runfiles)]

hugo_serve = rule(
    attrs = {
        # The hugo executable
        "hugo": attr.label(
            default = "@hugo//:hugo",
            allow_files = True,
            executable = True,
            cfg = "exec",
        ),
        "dep": attr.label_list(
            default = [],
        ),
        # Dart Sass, needed by themes that compile SCSS
        "dart_sass": attr.label(
            default = "@dart_sass//:files",
            allow_files = True,
        ),
        # Workspace-relative site directory to serve directly. Enables Hugo
        # to watch and rebuild as source files change.
        "source_dir": attr.string(),
        # Themes to serve from Bazel instead of a themes/ directory in the site.
        "themes": attr.label_list(
            providers = [HugoThemeInfo],
        ),
        # Disable fast render
        "disable_fast_render": attr.bool(
            default = False,
        ),
        # Emit quietly
        "quiet": attr.bool(
            default = True,
        ),
        # Emit verbose
        "verbose": attr.bool(
            default = False,
        ),
        "_windows_constraint": attr.label(
            default = "@platforms//os:windows",
        ),
    },
    implementation = _hugo_serve_impl,
    executable = True,
)
