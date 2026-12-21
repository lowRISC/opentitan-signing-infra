#!/usr/bin/env bash
#
# Copyright lowRISC contributors (OpenTitan project).
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0

set -o pipefail

FILES_TO_CHECK=(@FILES@)

IS_NEGATIVE_TEST=@IS_NEGATIVE_TEST@
OPENTITANTOOL=@OPENTITANTOOL@
VERIFY_ARGS=(@VERIFY_ARGS@)
ECDSA_KEY=@ECDSA_KEY@
SPX_KEY=@SPX_KEY@
MLDSA_KEY=@MLDSA_KEY@
KEY_ARGS=()
RESULT_STATUS=0
WORK_DIR="$(mktemp -d)" || exit 1
trap 'rm -rf "${WORK_DIR}"' EXIT

echo "___Starting signature verification & manifest key verification___"

if [[ ${#FILES_TO_CHECK[@]} -eq 0 ]]; then
  echo "Error: no files provided to verify."
  exit 1
fi

# If an ECDSA key is provided, verify the file exists and include it.
if [[ -n "$ECDSA_KEY" ]]; then
  if [[ ! -f "$ECDSA_KEY" ]]; then
    echo "Error: ECDSA key file not found: ${ECDSA_KEY}"
    exit 1
  fi
  KEY_ARGS+=("--ecdsa-key=${ECDSA_KEY}")
fi

# If an SPX / SLH-DSA key is provided, verify the file exists and include it.
if [[ -n "$SPX_KEY" ]]; then
  if [[ ! -f "$SPX_KEY" ]]; then
    echo "Error: SPX key file not found: ${SPX_KEY}"
    exit 1
  fi
  KEY_ARGS+=("--spx-key=${SPX_KEY}")
fi

# If an ML-DSA key is provided, verify the file exists and include it.
if [[ -n "$MLDSA_KEY" ]]; then
  if [[ ! -f "$MLDSA_KEY" ]]; then
    echo "Error: ML-DSA key file not found: ${MLDSA_KEY}"
    exit 1
  fi
  KEY_ARGS+=("--mldsa-key=${MLDSA_KEY}")
fi

for file in "${FILES_TO_CHECK[@]}"
do
  if [[ ! -f "${file}" ]]; then
    echo "Error: file to verify not found: ${file}"
    exit 1
  fi
  file_failed=0

  # TEST 1: ECDSA key and/or PQ key integrity
  # If there are keys to verify, perform manifest update
  if [[ ${#KEY_ARGS[@]} -ne 0 ]]; then
    echo -n "Checking key material in ${file}..."
    # We process the original file through the tool to ensure it has the
    # same serialization (e.g. null extension handling) as the version
    # with updated public keys we are about to generate.
    orig="${WORK_DIR}/manifest_test_original"
    updated="${WORK_DIR}/manifest_test_key_verify"
    if ! "${OPENTITANTOOL}" --rcfile= image manifest update \
      --private-keys-sign=false \
      --output="${orig}" \
      "${file}"; then
      echo "failed (baseline manifest update failed)."
      file_failed=1
    elif ! "${OPENTITANTOOL}" --rcfile= image manifest update \
      --private-keys-sign=false \
      "${KEY_ARGS[@]}" \
      --output="${updated}" \
      "${file}"; then
      echo "failed (keyed manifest update failed)."
      file_failed=1
    elif cmp -s "${orig}" "${updated}"; then
      echo "ok."
    else
      echo "failed."
      file_failed=1
    fi
  fi

  echo -n "Checking signature of ${file}..."

  # TEST 2: Signature verification
  if "${OPENTITANTOOL}" --rcfile= image manifest verify "${VERIFY_ARGS[@]}" "${file}"; then
    echo "ok."
  else
    echo "failed."
    file_failed=1
  fi

  if [[ "$IS_NEGATIVE_TEST" == "True" ]]; then
    if [[ ${file_failed} -eq 0 ]]; then
      echo "Negative test error: verification unexpectedly passed for ${file}."
      RESULT_STATUS=1
    fi
  else
    if [[ ${file_failed} -ne 0 ]]; then
      RESULT_STATUS=1
    fi
  fi
done

echo "Status: $RESULT_STATUS"

exit $RESULT_STATUS
