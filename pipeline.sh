#!/bin/bash
set -Eeuo pipefail

ROOT_DIR=/opt/Synb0-DISCO/ADNI4-ASL
NUM_FOLDS=5
TOPUP=1
USE_VENV=0
MNI_T1_1_MM_FILE="$ROOT_DIR/atlases/mni_icbm152_t1_tal_nlin_asym_09c.nii.gz"

die() {
    echo "Error: $*" >&2
    exit 1
}

usage() {
    cat >&2 <<'EOF'
Usage: pipeline.sh [options] INPUT_DIR OUTPUT_DIR

Options:
  -i, --notopup      Skip FSL topup
  -s, --stripped     Use the skull-stripped MNI template
  -v, --usevenv      Activate $ROOT_DIR/venv
  -h, --help         Show this help
EOF
}

trap 'die "Caught signal or command failure"' ERR SIGINT SIGTERM

POSITIONAL=()
for arg in "$@"; do
    case "$arg" in
        -i|--notopup) TOPUP=0 ;;
        -s|--stripped)
            MNI_T1_1_MM_FILE="$ROOT_DIR/atlases/mni_icbm152_t1_tal_nlin_asym_09c_mask.nii.gz"
            ;;
        -v|--usevenv) USE_VENV=1 ;;
        -h|--help) usage; exit 0 ;;
        -* ) die "Unknown option: $arg" ;;
        *) POSITIONAL+=("$arg") ;;
    esac
done

if (( ${#POSITIONAL[@]} != 2 )); then
    usage
    exit 1
fi

INPUTS=${POSITIONAL[0]}
OUTPUTS=${POSITIONAL[1]}

[[ -d "$INPUTS" ]] || die "Input directory does not exist: $INPUTS"
mkdir -p "$OUTPUTS"

if (( USE_VENV == 1 || -f "$ROOT_DIR/venv/bin/activate" )) ; then
    [[ -f "$ROOT_DIR/venv/bin/activate" ]] || die "Virtual environment not found: $ROOT_DIR/venv"
    # shellcheck disable=SC1091
    source "$ROOT_DIR/venv/bin/activate"
fi

for required_file in \
    "$INPUTS/b0.nii.gz" \
    "$INPUTS/T1.nii.gz" \
    "$INPUTS/M0_to_T1_rigid_init.nii.gz" \
    "$INPUTS/M0_to_T1_rigid_init.mat" \
    "$MNI_T1_1_MM_FILE" \
    "$ROOT_DIR/atlases/mni_icbm152_t1_tal_nlin_asym_09c_2_5.nii.gz" \
    "$ROOT_DIR/synb0.cnf" \
    "$ROOT_DIR/prepare_input.sh" \
    "$ROOT_DIR/inference.py"; do
    [[ -f "$required_file" ]] || die "Required file not found: $required_file"
done

if (( TOPUP == 1)); then
    [[ -f "$INPUTS/acqparams.txt" ]] || die "Required topup file not found: $INPUTS/acqparams.txt"
fi

# Set up FreeSurfer
export FSVERSION=7.4.1
export FREESURFER_HOME=/opt/freesurfer/7.4.1
export FS_LICENSE="$FREESURFER_HOME/license.txt"
export PERL5LIB="$FREESURFER_HOME/mni/share/perl5"
export PATH="$PATH:$FREESURFER_HOME/bin:$FREESURFER_HOME/fsfast/bin:$FREESURFER_HOME/tktools:$FREESURFER_HOME/mni/bin"
[[ -f "$FREESURFER_HOME/SetUpFreeSurfer.sh" ]] || die "FreeSurfer setup not found: $FREESURFER_HOME"
# shellcheck disable=SC1091
source "$FREESURFER_HOME/SetUpFreeSurfer.sh"

# Set up FSL
export FSLVERSION=6.0.6.5
export FSLOUTPUTTYPE=NIFTI_GZ
export FSLDIR=/opt/fsl/6.0.6.5
export PATH="$PATH:$FSLDIR/bin"
[[ -f "$FSLDIR/etc/fslconf/fsl.sh" ]] || die "FSL setup not found: $FSLDIR"
# shellcheck disable=SC1091
source "$FSLDIR/etc/fslconf/fsl.sh"

# Set up ANTs
export ANTSVERSION=2.6.3
export ANTSPATH=/opt/ants/2.6.3/bin
export PATH="$PATH:$ANTSPATH"

for command_name in python3.9 fslmerge fslmaths antsApplyTransforms antsRegistrationSyNQuick.sh c3d_affine_tool; do
    command -v "$command_name" >/dev/null 2>&1 || die "Required command not found: $command_name"
done
if (( TOPUP == 1)); then
    command -v topup >/dev/null 2>&1 || die "topup requested but is not installed"
fi

# Prepare input
"$ROOT_DIR/prepare_input.sh" \
    "$INPUTS/b0.nii.gz" \
    "$INPUTS/T1.nii.gz" \
    "$MNI_T1_1_MM_FILE" \
    "$ROOT_DIR/atlases/mni_icbm152_t1_tal_nlin_asym_09c_2_5.nii.gz" \
    "$INPUTS/M0_to_T1_rigid_init.nii.gz" \
    "$INPUTS/M0_to_T1_rigid_init.mat" \
    "$OUTPUTS"

# Run inference
fold_outputs=()
for i in $(seq 1 "$NUM_FOLDS"); do
    echo "Performing inference on FOLD: $i"
    model_matches=("$ROOT_DIR"/dual_channel_unet/"num_fold_${i}_total_folds_${NUM_FOLDS}_seed_1_num_epochs_100_lr_0.0001_betas_"*"_weight_decay_1e-05_num_epoch_"*.pth)
    (( ${#model_matches[@]} == 1 )) || die "Expected exactly one model checkpoint for fold $i, found ${#model_matches[@]}"
    fold_output="$OUTPUTS/b0_u_lin_atlas_2_5_FOLD_${i}.nii.gz"
    fold_outputs+=("$fold_output")
    python3.9 "$ROOT_DIR/inference.py" \
        "$OUTPUTS/T1_norm_lin_atlas_2_5.nii.gz" \
        "$OUTPUTS/b0_d_lin_atlas_2_5.nii.gz" \
        "$fold_output" \
        "${model_matches[0]}"
done

# Take mean
echo Taking ensemble average
fslmerge -t "$OUTPUTS/b0_u_lin_atlas_2_5_merged.nii.gz" "${fold_outputs[@]}"
fslmaths "$OUTPUTS/b0_u_lin_atlas_2_5_merged.nii.gz" -Tmean "$OUTPUTS/b0_u_lin_atlas_2_5.nii.gz"

# Apply inverse transform to undistorted b0
echo Applying inverse xform to undistorted b0
antsApplyTransforms -d 3 \
    -i "$OUTPUTS/b0_u_lin_atlas_2_5.nii.gz" \
    -r "$INPUTS/b0.nii.gz" \
    -n BSpline \
    -t "[$OUTPUTS/M0_to_T1_rigid_init_ANTS.txt,1]" \
    -t "[$OUTPUTS/ANTS0GenericAffine.mat,1]" \
    -o "$OUTPUTS/b0_u.nii.gz"

# Smooth image
echo Applying slight smoothing to distorted b0
fslmaths "$INPUTS/b0.nii.gz" -s 1.15 "$OUTPUTS/b0_d_smooth.nii.gz"

if (( TOPUP == 1)); then
    echo Running topup
    fslmerge -t "$OUTPUTS/b0_all.nii.gz" \
        "$OUTPUTS/b0_d_smooth.nii.gz" \
        "$OUTPUTS/b0_u.nii.gz"
    topup -v \
        --imain="$OUTPUTS/b0_all.nii.gz" \
        --datain="$INPUTS/acqparams.txt" \
        --config="$ROOT_DIR/synb0.cnf" \
        --iout="$OUTPUTS/b0_all_topup" \
        --out="$OUTPUTS/topup"
fi

echo FINISHED!!!
