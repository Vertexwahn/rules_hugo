load("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")

HUGO_BUILD_FILE = """
package(default_visibility = ["//visibility:public"])
exports_files(["hugo"])
"""

HUGO_WINDOWS_BUILD_FILE = """
package(default_visibility = ["//visibility:public"])
exports_files(["hugo.exe"])
alias(
    name = "hugo",
    actual = ":hugo.exe",
)
"""

def _platform(repository_ctx):
    os_name = repository_ctx.os.name.lower()
    arch = repository_ctx.os.arch.lower()
    arch = "arm64" if arch in ("aarch64", "arm64") else "amd64"
    if "windows" in os_name:
        return "windows", arch
    if "mac" in os_name or "darwin" in os_name:
        # Hugo ships a single universal package for macOS.
        return "darwin", "universal"
    return "linux", arch

def _hugo_repository_impl(repository_ctx):
    hugo = "hugo"
    if repository_ctx.attr.extended:
        hugo = "hugo_extended"

    os_key, arch = _platform(repository_ctx)
    os_arch = repository_ctx.attr.os_arch or "{}-{}".format(os_key, arch)
    archive_type = {"windows": "zip", "darwin": "pkg", "linux": "tar.gz"}[os_key]
    build_file = HUGO_WINDOWS_BUILD_FILE if os_key == "windows" else HUGO_BUILD_FILE

    key = "{}_{}_{}".format(hugo, os_key, arch)
    sha256 = repository_ctx.attr.sha256_values.get(key)
    if not sha256:
        fail("A SHA-256 checksum for '{}' must be provided in sha256_values (available: {})".format(
            key,
            sorted(repository_ctx.attr.sha256_values.keys()),
        ))

    url = "https://github.com/gohugoio/hugo/releases/download/v{version}/{hugo}_{version}_{os_arch}.{archive_type}".format(
        hugo = hugo,
        os_arch = os_arch,
        archive_type = archive_type,
        version = repository_ctx.attr.version,
    )

    if archive_type == "pkg":
        repository_ctx.download(
            url = url,
            output = "hugo.pkg",
            sha256 = sha256,
        )
        expanded_path = repository_ctx.path("hugo-expanded")
        result = repository_ctx.execute([
            "/usr/sbin/pkgutil",
            "--expand-full",
            str(repository_ctx.path("hugo.pkg")),
            str(expanded_path),
        ])
        if result.return_code:
            fail("Failed to expand Hugo macOS package: %s" % result.stderr)

        result = repository_ctx.execute([
            "/usr/bin/find",
            str(expanded_path),
            "-type",
            "f",
            "-name",
            "hugo",
        ])
        if result.return_code:
            fail("Failed to locate Hugo in its macOS package: %s" % result.stderr)
        hugo_path = result.stdout.strip()
        if not hugo_path:
            fail("Hugo executable was not found in the macOS package")
        repository_ctx.symlink(hugo_path, "hugo")
    else:
        repository_ctx.download_and_extract(
            url = url,
            sha256 = sha256,
        )

    repository_ctx.file("BUILD.bazel", build_file)

hugo_repository = repository_rule(
    _hugo_repository_impl,
    attrs = {
        "version": attr.string(
            default = "0.55.5",
            doc = "The hugo version to use",
        ),
        "sha256_values": attr.string_dict(
            doc = "SHA-256 checksums keyed by `<binary>_<os>_<arch>`, e.g. `hugo_linux_amd64`, " +
                  "`hugo_linux_arm64`, `hugo_darwin_universal`, `hugo_windows_amd64`, " +
                  "`hugo_windows_arm64` (`hugo_extended_...` if `extended` is set).",
        ),
        "os_arch": attr.string(
            doc = "The os arch value. If empty, autodetect it",
        ),
        "extended": attr.bool(
            doc = "Use extended hugo version",
        ),
    },
)
