# Copyright lowRISC contributors (OpenTitan project).
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0

load("//signing:util.bzl", "KeySetInfo", "key_from_dict")
load("//toolchains/opentitantool:opentitantool.bzl", "OPENTITANTOOL_TOOLCHAIN")

# Note: RSA keys are not used and as such are not supported in signature tests;
# support for RSA keys will be dropped in the future.

def _signature_test_impl(ctx):
    keys = []
    opentitantool = ctx.toolchains[OPENTITANTOOL_TOOLCHAIN].tools.executable
    script = ctx.actions.declare_file("{}.bash".format(ctx.label.name))
    verify_args = []
    ecdsa_key = key_from_dict(ctx.attr.ecdsa_key, "ecdsa_key")
    spx_key = key_from_dict(ctx.attr.spx_key, "spx_key")
    mldsa_key = key_from_dict(ctx.attr.mldsa_key, "mldsa_key")

    selected_ecdsa_key_path = ""
    selected_spx_key_path = ""
    selected_mldsa_key_path = ""

    # If a `spx_domain` is specified, we always use that, no matter what the key declares.
    # This allows testing with differing signature modes.
    if ctx.attr.spx_domain != "":
        verify_args.extend(["--spx", "--domain", ctx.attr.spx_domain])
    elif spx_key:
        spx_domain = spx_key.config.get("domain", "Pure")
        verify_args.extend(["--spx", "--domain", spx_domain])

    if ecdsa_key:
        selected_ecdsa_key_path = ecdsa_key.file.short_path
        keys.append(ecdsa_key.file)
    if spx_key:
        selected_spx_key_path = spx_key.file.short_path
        keys.append(spx_key.file)
    if mldsa_key:
        selected_mldsa_key_path = mldsa_key.file.short_path
        keys.append(mldsa_key.file)
        verify_args.append("--mldsa")
        if not ecdsa_key:
            verify_args.append("--ecdsa=false")

    files = [f.short_path for f in ctx.files.srcs]
    ctx.actions.expand_template(
        template = ctx.file._script,
        output = script,
        substitutions = {
            "@FILES@": " ".join(files),
            "@OPENTITANTOOL@": opentitantool.short_path,
            "@VERIFY_ARGS@": " ".join(verify_args),
            "@ECDSA_KEY@": selected_ecdsa_key_path,
            "@SPX_KEY@": selected_spx_key_path,
            "@MLDSA_KEY@": selected_mldsa_key_path,
            "@IS_NEGATIVE_TEST@": str(ctx.attr.negative_test),
        },
        is_executable = True,
    )

    return [
        DefaultInfo(
            runfiles = ctx.runfiles(files = ctx.files.srcs + keys + [opentitantool]),
            executable = script,
        ),
    ]

signature_test = rule(
    implementation = _signature_test_impl,
    attrs = {
        "srcs": attr.label_list(allow_files = True, doc = "Signed binary sources"),
        "ecdsa_key": attr.label_keyed_string_dict(
            providers = [[KeySetInfo], [DefaultInfo]],
            allow_files = True,
            doc = "ECDSA public key to validate this image",
        ),
        "spx_key": attr.label_keyed_string_dict(
            providers = [[KeySetInfo], [DefaultInfo]],
            allow_files = True,
            doc = "SPHINCS+ / SLH-DSA public key to validate this image",
        ),
        "mldsa_key": attr.label_keyed_string_dict(
            providers = [[KeySetInfo], [DefaultInfo]],
            allow_files = True,
            doc = "ML-DSA public key to validate this image",
        ),
        "negative_test": attr.bool(
            default = False,
            doc = "Whether this is a negative test case.",
        ),
        "spx_domain": attr.string(
            default = "",
            values = [
                "",
                "Pure",
                "PrehashedSha256",
                "PreHashedSha256",
                "PrehashedSha384",
                "PreHashedSha384",
            ],
            doc = "The SPHINCS+ / SLH-DSA signature mode to use for signing. If unspecified, uses the key's mode instead.",
        ),
        "_script": attr.label(
            default = "//signing:signature_test.template.sh",
            doc = "The shell script to execute for the test.",
            allow_single_file = True,
            executable = True,
            cfg = "exec",
        ),
    },
    toolchains = [
        OPENTITANTOOL_TOOLCHAIN,
    ],
    test = True,
)

def _ownership_signature_test_impl(ctx):
    keys = []
    opentitantool = ctx.toolchains[OPENTITANTOOL_TOOLCHAIN].tools.executable
    script = ctx.actions.declare_file("{}.bash".format(ctx.label.name))

    selected_ecdsa_key_path = ""
    selected_spx_key_path = ""
    selected_ecdsa_sig_path = ""
    selected_spx_sig_path = ""

    if ctx.file.ecdsa_key:
        selected_ecdsa_key_path = ctx.file.ecdsa_key.short_path
        keys.append(ctx.file.ecdsa_key)
    if ctx.file.spx_key:
        selected_spx_key_path = ctx.file.spx_key.short_path
        keys.append(ctx.file.spx_key)

    if ctx.file.ecdsa_signature:
        selected_ecdsa_sig_path = ctx.file.ecdsa_signature.short_path
        keys.append(ctx.file.ecdsa_signature)
    if ctx.file.spx_signature:
        selected_spx_sig_path = ctx.file.spx_signature.short_path
        keys.append(ctx.file.spx_signature)

    files = [f.short_path for f in ctx.files.srcs]
    ctx.actions.expand_template(
        template = ctx.file._script,
        output = script,
        substitutions = {
            "@FILES@": " ".join(files),
            "@OPENTITANTOOL@": opentitantool.short_path,
            "@ECDSA_KEY@": selected_ecdsa_key_path,
            "@SPX_KEY@": selected_spx_key_path,
            "@ECDSA_SIG@": selected_ecdsa_sig_path,
            "@SPX_SIG@": selected_spx_sig_path,
            "@IS_NEGATIVE_TEST@": str(ctx.attr.negative_test),
        },
        is_executable = True,
    )

    return [
        DefaultInfo(
            runfiles = ctx.runfiles(files = ctx.files.srcs + keys + [opentitantool]),
            executable = script,
        ),
    ]

ownership_signature_test = rule(
    implementation = _ownership_signature_test_impl,
    attrs = {
        "srcs": attr.label_list(allow_files = True, doc = "Owner blocks to verify"),
        "ecdsa_key": attr.label(
            allow_single_file = True,
            doc = "ECDSA public key to validate this image",
        ),
        "spx_key": attr.label(
            allow_single_file = True,
            doc = "SPHINCS+/SLH-DSA public key to validate this image",
        ),
        "ecdsa_signature": attr.label(
            allow_single_file = True,
            doc = "File containing the detached ECDSA signature",
        ),
        "spx_signature": attr.label(
            allow_single_file = True,
            doc = "File containing the detached SPHINCS+/SLH-DSA signature",
        ),
        "negative_test": attr.bool(
            default = False,
            doc = "Whether this is a negative test case.",
        ),
        "_script": attr.label(
            default = "//signing:ownership_signature_test.template.sh",
            doc = "The shell script to execute for the test.",
            allow_single_file = True,
            executable = True,
            cfg = "exec",
        ),
    },
    toolchains = [
        OPENTITANTOOL_TOOLCHAIN,
    ],
    test = True,
)
