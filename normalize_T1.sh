#!/bin/bash
set -Eeuo pipefail

JOB_PATH=
cleanup() {
    if [[ -n "${JOB_PATH:-}" && -d "$JOB_PATH" ]]; then
        rm -rf -- "$JOB_PATH"
    fi
}
trap cleanup EXIT
trap 'echo "Error: caught signal or command failure" >&2' ERR SIGINT SIGTERM

if (( $# != 3)); then
    echo "Usage: $0 T1_INPUT T1_N3_OUTPUT T1_NORMALIZED_OUTPUT" >&2
    exit 1
fi

T1_PATH=$1
T1_N3_PATH=$2
T1_NORM_PATH=$3

[[ -f "$T1_PATH" ]] || { echo "T1 input not found: $T1_PATH" >&2; exit 1; }
mkdir -p "$(dirname -- "$T1_N3_PATH")"
mkdir -p "$(dirname -- "$T1_NORM_PATH")"

for command_name in mri_convert mri_nu_correct.mni mri_normalize; do
    command -v "$command_name" >/dev/null 2>&1 || { echo "Required command not found: $command_name" >&2; exit 1; }
done

printf 'T1 normalization inputs:\n  T1: %s\n  N3 output: %s\n  Normalized output: %s\n' \
    "$T1_PATH" "$T1_N3_PATH" "$T1_NORM_PATH"

JOB_PATH=$(mktemp -d)
echo "Job directory: $JOB_PATH"

cp -- "$T1_PATH" "$JOB_PATH/T1.nii.gz"
mri_convert "$JOB_PATH/T1.nii.gz" "$JOB_PATH/T1.mgz"
mri_nu_correct.mni --i "$JOB_PATH/T1.mgz" --o "$JOB_PATH/T1_N3.mgz" --n 2
mri_convert "$JOB_PATH/T1_N3.mgz" "$T1_N3_PATH"
mri_normalize -g 1 -mprage "$JOB_PATH/T1_N3.mgz" "$JOB_PATH/T1_norm.mgz"
mri_convert "$JOB_PATH/T1_norm.mgz" "$T1_NORM_PATH"
