# Copyright lowRISC contributors (OpenTitan project).
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0

"""Signing macros / rules for signing binaries.
"""

load("//signing:framing.bzl", "post_signing_attach", "presigning_artifacts")
load("//signing:util.bzl", "get_override", "key_from_dict", "local_mldsa_sign", "local_spx_sign", "signing_tool_info")
load("//toolchains/opentitantool:opentitantool.bzl", "OPENTITANTOOL_TOOLCHAIN")

def _clear_if_none_key(key_attr):
    """Clear the key attribute if it is set to "none_key".

    Args:
        key_attr: The key attribute.
    Returns:
        The key attribute if it is not set to "none_key" or {}.
    """
    if not key_attr:
        return None

    key, _ = key_attr.items()[0]

    if key.label.name == "none_key":
        return None

    return key_attr

def sign_binary(ctx, opentitantool, **kwargs):
    """Sign a binary.

    Args:
      ctx: The rule context.
      opentitantool: An opentitantool FilesToRun provider.
      **kwargs: Overrides of values normally retrived from the context object.
        ecdsa_key: The ECDSA signing key.
        rsa_key: The RSA signing key.
        spx_key: The SPHINCS+ / SLH-DSA signing key.
        mldsa_key: The ML-DSA-87 signing key.
        bin: The input binary.
        manifest: The manifest header.
    Returns:
        A dict of all of the signing artifacts:
          pre: The pre-signing binary (input binary with manifest changes applied).
          digest: The SHA256 hash over the pre-signing binary.
          spxmsg: The SPHINCS+ / SLH-DSA message to be signed.
          mldsamsg: The ML-DSA-87 message to be signed.
          ecdsa_sig: The ECDSA signature of the digest.
          rsa_sig: The RSA signature of the digest.
          spx_sig: The SPHINCS+ / SLH-DSA signature over the message.
          mldsa_sig: The ML-DSA-87 signature over the message.
          signed: The final signed binary.
    """
    key_attr = get_override(ctx, "attr.ecdsa_key", kwargs)
    key_attr = _clear_if_none_key(key_attr)

    ecdsa_key = key_from_dict(key_attr, "ecdsa_key")

    rsa_attr = get_override(ctx, "attr.rsa_key", kwargs)
    rsa_attr = _clear_if_none_key(rsa_attr)

    if rsa_attr and key_attr:
        fail("Only one of ECDSA or RSA key should be provided")

    if rsa_attr:
        # Select RSA as the key attribute since at this point we have already
        # determined that only one of ECDSA or RSA key should be provided.
        key_attr = rsa_attr

    rsa_key = key_from_dict(rsa_attr, "rsa_key")
    spx_attr = _clear_if_none_key(get_override(ctx, "attr.spx_key", kwargs))
    spx_key = key_from_dict(spx_attr, "spx_key")
    mldsa_attr = _clear_if_none_key(
        get_override(ctx, "attr.mldsa_key", kwargs) if ("mldsa_key" in kwargs or hasattr(ctx.attr, "mldsa_key")) else None,
    )
    mldsa_key = key_from_dict(mldsa_attr, "mldsa_key")

    manifest = get_override(ctx, "attr.manifest", kwargs)

    artifacts = presigning_artifacts(
        ctx,
        opentitantool,
        get_override(ctx, "file.bin", kwargs),
        manifest,
        ecdsa_key,
        rsa_key,
        spx_key,
        mldsa_key = mldsa_key,
        keyname_in_filenames = True,
    )
    if key_attr:
        tool, signing_func, profile = signing_tool_info(ctx, key_attr, opentitantool)
        ecdsa_sig, rsa_sig, spx_sig = signing_func(
            ctx,
            tool,
            artifacts.digest,
            ecdsa_key,
            rsa_key,
            artifacts.spxmsg,
            spx_key,
            profile,
        )
    else:
        ecdsa_sig, rsa_sig, spx_sig = None, None, None
        if spx_key:
            spx_tool, _, _ = signing_tool_info(ctx, spx_attr, opentitantool)
            if spx_tool.location != "local":
                fail("Only local SPX / SLH-DSA signing without ECDSA/RSA is supported; got location {}".format(spx_tool.location))
            spx_sig = local_spx_sign(ctx, spx_tool, artifacts.spxmsg, spx_key)
    mldsa_sig = None
    if mldsa_key:
        mldsa_tool, _, _ = signing_tool_info(ctx, mldsa_attr, opentitantool)
        if mldsa_tool.location != "local":
            fail("Only local ML-DSA signing is supported; got location {}".format(mldsa_tool.location))
        mldsa_sig = local_mldsa_sign(ctx, mldsa_tool, artifacts.mldsamsg, mldsa_key)
    signed = post_signing_attach(
        ctx,
        opentitantool,
        artifacts.pre,
        ecdsa_sig,
        rsa_sig,
        spx_sig,
        mldsa_sig = mldsa_sig,
    )
    return {
        "pre": artifacts.pre,
        "digest": artifacts.digest,
        "spxmsg": artifacts.spxmsg,
        "mldsamsg": artifacts.mldsamsg,
        "ecdsa_sig": ecdsa_sig,
        "rsa_sig": rsa_sig,
        "spx_sig": spx_sig,
        "mldsa_sig": mldsa_sig,
        "signed": signed,
    }

def _sign_bin_impl(ctx):
    opentitantool = ctx.toolchains[OPENTITANTOOL_TOOLCHAIN].tools.executable
    result = sign_binary(ctx, opentitantool)
    return [
        DefaultInfo(files = depset([result["signed"]]), data_runfiles = ctx.runfiles(files = [result["signed"]])),
    ]

sign_bin = rule(
    implementation = _sign_bin_impl,
    attrs = {
        "bin": attr.label(allow_single_file = True),
        "ecdsa_key": attr.label_keyed_string_dict(
            allow_files = True,
            doc = "ECDSA public key to validate this image",
        ),
        "rsa_key": attr.label_keyed_string_dict(
            allow_files = True,
            doc = "RSA public key to validate this image",
        ),
        "spx_key": attr.label_keyed_string_dict(
            allow_files = True,
            doc = "SPHINCS+ / SLH-DSA public key to validate this image",
        ),
        "mldsa_key": attr.label_keyed_string_dict(
            allow_files = True,
            doc = "ML-DSA public key to validate this image",
        ),
        "manifest": attr.label(allow_single_file = True, mandatory = True),
    },
    toolchains = [
        OPENTITANTOOL_TOOLCHAIN,
    ],
    doc = "Sign a binary with the specified keys.",
)
