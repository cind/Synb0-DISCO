#!/bin/bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT_DIR=${ROOT_DIR:-$SCRIPT_DIR}
NUM_FOLDS=5

usage() {
    cat >&2 <<'EOF'
Usage: run_inference.sh INPUT_DIR OUTPUT_DIR
EOF
}

trap 'echo "Error: caught signal or command failure" >&2' ERR SIGINT SIGTERM

if (( $# != 2)); then
    usage
    exit 1
fi

INPUTS=$1
OUTPUTS=$2

[[ -d "$INPUTS" ]] || { echo "Input directory not found: $INPUTS" >&2; exit 1; }
mkdir -p "$OUTPUTS"

if [[ -f "$ROOT_DIR/venv/bin/activate" ]]; then
    # shellcheck disable=SC1091
    source "$ROOT_DIR/venv/bin/activate"
fi

command -v python3.9 >/dev/null 2>&1 || { echo 'python3.9 not found' >&2; exit 1; }
command -v fslmerge >/dev/null 2>&1 || { echo 'fslmerge not found' >&2; exit 1; }
command -v fslmaths >/dev/null 2>&1 || { echo 'fslmaths not found' >&2; exit 1; }

fold_outputs=()
for i in $(seq 1 "$NUM_FOLDS"); do
    echo "Performing inference on FOLD: $i"
    model_matches=("$ROOT_DIR"/dual_channel_unet/"num_fold_${i}_total_folds_${NUM_FOLDS}_seed_1_num_epochs_100_lr_0.0001_betas_"*"_weight_decay_1e-05_num_epoch_"*.pth)
    (( ${#model_matches[@]} == 1 )) || {
        echo "Expected exactly one model checkpoint for fold $i, found ${#model_matches[@]}" >&2
        exit 1
    }

    fold_output="$OUTPUTS/b0_u_lin_atlas_2_5_FOLD_${i}.nii.gz"
    fold_outputs+=("$fold_output")
    python3.9 "$ROOT_DIR/inference.py" \
        "$OUTPUTS/T1_norm_lin_atlas_2_5.nii.gz" \
        "$OUTPUTS/b0_d_lin_atlas_2_5.nii.gz" \
        "$fold_output" \
        "${model_matches[0]}"
done

fslmerge -t "$OUTPUTS/b0_u_lin_atlas_2_5_merged.nii.gz" "${fold_outputs[@]}"
fslmaths "$OUTPUTS/b0_u_lin_atlas_2_5_merged.nii.gz" -Tmean "$OUTPUTS/b0_u_lin_atlas_2_5.nii.gz"
