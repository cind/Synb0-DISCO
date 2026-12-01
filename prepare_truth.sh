#!/bin/bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT_DIR=${ROOT_DIR:-$SCRIPT_DIR}
JOB_PATH=
cleanup() {
    if [[ -n "${JOB_PATH:-}" && -d "$JOB_PATH" ]]; then
        rm -rf -- "$JOB_PATH"
    fi
}
trap cleanup EXIT
trap 'echo "Error: caught signal or command failure" >&2' ERR SIGINT SIGTERM

if (( $# != 8)); then
    echo "Usage: $0 B0_U T1 T1_ATLAS T1_ATLAS_2_5 T1_MASK ANTS_AFFINE ANTS_WARP RESULTS_DIR" >&2
    exit 1
fi

B0_U_PATH=$1
T1_PATH=$2
T1_ATLAS_PATH=$3
T1_ATLAS_2_5_PATH=$4
T1_MASK_PATH=$5
ANTS_AFFINE_PATH=$6
ANTS_WARP_PATH=$7
RESULTS_PATH=$8

for required_file in "$B0_U_PATH" "$T1_PATH" "$T1_ATLAS_PATH" "$T1_ATLAS_2_5_PATH" "$T1_MASK_PATH" "$ANTS_AFFINE_PATH" "$ANTS_WARP_PATH"; do
    [[ -f "$required_file" ]] || { echo "Required file not found: $required_file" >&2; exit 1; }
done

for command_name in epi_reg c3d_affine_tool antsApplyTransforms; do
    command -v "$command_name" >/dev/null 2>&1 || { echo "Required command not found: $command_name" >&2; exit 1; }
done

mkdir -p "$RESULTS_PATH"
JOB_PATH=$(mktemp -d)

echo 'Registering undistorted b0 to T1'
EPI_REG_U_PATH="$JOB_PATH/epi_reg_u"
EPI_REG_U_MAT_PATH="$JOB_PATH/epi_reg_u.mat"
epi_reg --epi="$B0_U_PATH" --t1="$T1_PATH" --t1brain="$T1_MASK_PATH" --out="$EPI_REG_U_PATH"

EPI_REG_U_ANTS_PATH="$JOB_PATH/epi_reg_u_ANTS.txt"
c3d_affine_tool \
    -ref "$T1_PATH" \
    -src "$B0_U_PATH" \
    "$EPI_REG_U_MAT_PATH" \
    -fsl2ras \
    -oitk "$EPI_REG_U_ANTS_PATH"

B0_U_LIN_ATLAS_2_5_PATH="$JOB_PATH/b0_u_lin_atlas_2_5.nii.gz"
antsApplyTransforms -d 3 \
    -i "$B0_U_PATH" \
    -r "$T1_ATLAS_2_5_PATH" \
    -n BSpline \
    -t "$ANTS_AFFINE_PATH" \
    -t "$EPI_REG_U_ANTS_PATH" \
    -o "$B0_U_LIN_ATLAS_2_5_PATH"

B0_U_NONLIN_ATLAS_2_5_PATH="$JOB_PATH/b0_u_nonlin_atlas_2_5.nii.gz"
antsApplyTransforms -d 3 \
    -i "$B0_U_PATH" \
    -r "$T1_ATLAS_2_5_PATH" \
    -n BSpline \
    -t "$ANTS_WARP_PATH" \
    -t "$ANTS_AFFINE_PATH" \
    -t "$EPI_REG_U_ANTS_PATH" \
    -o "$B0_U_NONLIN_ATLAS_2_5_PATH"

cp -- "$EPI_REG_U_MAT_PATH" "$RESULTS_PATH/"
cp -- "$EPI_REG_U_ANTS_PATH" "$RESULTS_PATH/"
cp -- "$B0_U_LIN_ATLAS_2_5_PATH" "$RESULTS_PATH/"
cp -- "$B0_U_NONLIN_ATLAS_2_5_PATH" "$RESULTS_PATH/"
