# SPDX-License-Identifier: Apache-2.0
"""Module extension that sets up the Hugo and Dart Sass binary repositories."""

load("//hugo:internal/dart_sass_repository.bzl", "dart_sass_repository")
load("//hugo:internal/hugo_repository.bzl", "hugo_repository")

_download = tag_class(
    attrs = {
        "name": attr.string(default = "hugo"),
        "version": attr.string(mandatory = True),
        "sha256_values": attr.string_dict(),
        "extended": attr.bool(default = False),
        "os_arch": attr.string(),
    },
)

_dart_sass = tag_class(
    attrs = {
        "name": attr.string(default = "dart_sass"),
        "version": attr.string(mandatory = True),
        "sha256_values": attr.string_dict(),
    },
)

def _hugo_impl(module_ctx):
    seen = {}
    for module in module_ctx.modules:
        for tag in module.tags.download:
            if tag.name in seen:
                continue
            seen[tag.name] = True
            hugo_repository(
                name = tag.name,
                version = tag.version,
                sha256_values = tag.sha256_values,
                extended = tag.extended,
                os_arch = tag.os_arch,
            )
        for tag in module.tags.dart_sass:
            if tag.name in seen:
                continue
            seen[tag.name] = True
            dart_sass_repository(
                name = tag.name,
                version = tag.version,
                sha256_values = tag.sha256_values,
            )

hugo = module_extension(
    implementation = _hugo_impl,
    tag_classes = {
        "download": _download,
        "dart_sass": _dart_sass,
    },
)
