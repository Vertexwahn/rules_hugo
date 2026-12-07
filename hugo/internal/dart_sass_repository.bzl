"""Repository rule that downloads a prebuilt Dart Sass release for the host platform."""

_BUILD_FILE = """
package(default_visibility = ["//visibility:public"])

exports_files(["{sass}"])

# The whole distribution is needed: the launcher script starts the bundled Dart VM.
filegroup(
    name = "files",
    srcs = glob(["**"]),
)
"""

def _platform(repository_ctx):
    os_name = repository_ctx.os.name.lower()
    arch = repository_ctx.os.arch.lower()
    arch = "arm64" if arch in ("aarch64", "arm64") else "x64"
    if "windows" in os_name:
        return "windows", arch, "zip", "sass.bat"
    if "mac" in os_name or "darwin" in os_name:
        return "macos", arch, "tar.gz", "sass"
    return "linux", arch, "tar.gz", "sass"

def _dart_sass_repository_impl(repository_ctx):
    os_key, arch, archive_type, sass = _platform(repository_ctx)
    version = repository_ctx.attr.version

    key = "dart_sass_{}_{}".format(os_key, arch)
    sha256 = repository_ctx.attr.sha256_values.get(key)
    if not sha256:
        fail("A SHA-256 checksum for '{}' must be provided in sha256_values (available: {})".format(
            key,
            sorted(repository_ctx.attr.sha256_values.keys()),
        ))

    repository_ctx.download_and_extract(
        url = "https://github.com/sass/dart-sass/releases/download/{version}/dart-sass-{version}-{os}-{arch}.{ext}".format(
            version = version,
            os = os_key,
            arch = arch,
            ext = archive_type,
        ),
        sha256 = sha256,
        stripPrefix = "dart-sass",
    )
    repository_ctx.file("BUILD.bazel", _BUILD_FILE.format(sass = sass))

dart_sass_repository = repository_rule(
    _dart_sass_repository_impl,
    attrs = {
        "version": attr.string(
            mandatory = True,
            doc = "The Dart Sass version to use",
        ),
        "sha256_values": attr.string_dict(
            doc = "SHA-256 checksums keyed by `dart_sass_<os>_<arch>`, e.g. `dart_sass_linux_x64`, " +
                  "`dart_sass_linux_arm64`, `dart_sass_macos_x64`, `dart_sass_macos_arm64`, " +
                  "`dart_sass_windows_x64`, `dart_sass_windows_arm64`.",
        ),
    },
)
