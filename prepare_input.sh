#!/bin/bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT_DIR=${ROOT_DIR:-$SCRIPT_DIR}

die() {
    echo "Error: $*" >&2
    exit 1
}

trap 'die "Caught signal or command failure"' ERR SIGINT SIGTERM

if (( $# != 7)); then
    echo "Usage: $0 B0_D T1 T1_ATLAS T1_ATLAS_2_5 INIT_REG INIT_REG_MAT RESULTS_DIR" >&2
    exit 1
fi

B0_D_PATH=$1
T1_PATH=$2
T1_ATLAS_PATH=$3
T1_ATLAS_2_5_PATH=$4
INIT_REG_PATH=$5
INIT_REG_MAT_PATH=$6
RESULTS_PATH=$7

printf 'Inputs:\n  Distorted b0: %s\n  T1: %s\n  T1 atlas: %s\n  2.5mm atlas: %s\n  Initial registration image: %s\n  Initial registration transform: %s\n  Results: %s\n' \
    "$B0_D_PATH" "$T1_PATH" "$T1_ATLAS_PATH" "$T1_ATLAS_2_5_PATH" \
    "$INIT_REG_PATH" "$INIT_REG_MAT_PATH" "$RESULTS_PATH"

for required_file in "$B0_D_PATH" "$T1_PATH" "$T1_ATLAS_PATH" "$T1_ATLAS_2_5_PATH" "$INIT_REG_PATH" "$INIT_REG_MAT_PATH"; do
    [[ -f "$required_file" ]] || die "Required file not found: $required_file"
done

mkdir -p "$RESULTS_PATH"

for command_name in mri_convert mri_nu_correct.mni mri_normalize c3d_affine_tool antsRegistrationSyNQuick.sh antsApplyTransforms; do
    command -v "$command_name" >/dev/null 2>&1 || die "Required command not found: $command_name"
done

# Normalize T1 using the whole-head T1.
echo 'Normalizing T1'
T1_N3_PATH="$RESULTS_PATH/T1_N3.nii.gz"
T1_NORM_PATH="$RESULTS_PATH/T1_norm.nii.gz"
"$ROOT_DIR/normalize_T1.sh" "$T1_PATH" "$T1_N3_PATH" "$T1_NORM_PATH"

# Convert the FSL initial M0-to-T1 transform to ANTs format.
echo 'Converting FSL transform to ANTs format'
INIT_REG_MAT_ANTS_PATH="$RESULTS_PATH/M0_to_T1_rigid_init_ANTS.txt"
c3d_affine_tool \
    -ref "$T1_PATH" \
    -src "$B0_D_PATH" \
    "$INIT_REG_MAT_PATH" \
    -fsl2ras \
    -oitk "$INIT_REG_MAT_ANTS_PATH"

# Register T1 to atlas space.
echo 'Running ANTs T1-to-atlas registration'
ANTS_OUT="$RESULTS_PATH/ANTS"
antsRegistrationSyNQuick.sh -d 3 -f "$T1_ATLAS_PATH" -m "$T1_PATH" -o "$ANTS_OUT"

AFFINE_PATH="${ANTS_OUT}0GenericAffine.mat"
[[ -f "$AFFINE_PATH" ]] || die "ANTs affine output not found: $AFFINE_PATH"

# Apply the linear transform to normalized T1.
echo 'Applying linear transform to T1'
T1_NORM_LIN_ATLAS_2_5_PATH="$RESULTS_PATH/T1_norm_lin_atlas_2_5.nii.gz"
antsApplyTransforms -d 3 \
    -i "$T1_NORM_PATH" \
    -r "$T1_ATLAS_2_5_PATH" \
    -n BSpline \
    -t "$AFFINE_PATH" \
    -o "$T1_NORM_LIN_ATLAS_2_5_PATH"

# Apply the linear transform to distorted b0.
echo 'Applying linear transform to distorted b0'
B0_D_LIN_ATLAS_2_5_PATH="$RESULTS_PATH/b0_d_lin_atlas_2_5.nii.gz"
antsApplyTransforms -d 3 \
    -i "$B0_D_PATH" \
    -r "$T1_ATLAS_2_5_PATH" \
    -n BSpline \
    -t "$AFFINE_PATH" \
    -t "$INIT_REG_MAT_ANTS_PATH" \
    -o "$B0_D_LIN_ATLAS_2_5_PATH"
