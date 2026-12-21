"""miracl flow count_cells: per-region cell counts from a segmentation.

Runs, in one go:
  1) patch generation (ace_generate_patch), only if the segmentation slices have not been
     cut into 512³ patches yet (skipped for ACE output, which already has them)
  2) instance segmentation (`miracl seg instance`)
  3) counting (`miracl seg count_neurons`)
"""

import argparse
import os
from pathlib import Path

from miracl.seg import (
    ace_generate_patch,
    miracl_instance_segmentation_interface,  # miracl seg instance: main(args)
    miracl_instance_segmentation_parser,     # its arguments: MIRACLInstanceSegParser().parsefn()
    miracl_seg_count_neurons_json,           # miracl seg count_neurons: parsefn() and main(args)
)

PROG_NAME = "count_cells"
FULL_PROG_NAME = f"miracl flow {PROG_NAME}"


def parsefn():
    parser = argparse.ArgumentParser(
        prog=FULL_PROG_NAME,
        formatter_class=argparse.RawDescriptionHelpFormatter,
        description="Count cells per atlas region from a segmentation.",
        add_help=False,  # -h is added below, so `miracl flow count_cells -h` shows this help
    )

    # Arguments of the steps this workflow runs (compute-canada-fix versions):
    #
    # ace_generate_patch.generate_patch_main(input_folder, output_folder)
    #   Only called if <output_dir>/generated_patches/percentage_brain_patch.json is missing.
    #   A Python function, not a miracl command. Both arguments are required, positional
    #   strings; there are no optional arguments (the 512 patch size is hard-coded).
    #   input_folder              required  folder of TIFF slices (*.tif/*.tiff, not subfolders),
    #                                       sorted by name, so slice numbers need leading zeros
    #   output_folder             required  patches go to <output_folder>/generated_patches/
    #   Writes patch_<z>_<n>.tiff (512³, zero-padded at the far edges, uint16), then
    #   percentage_brain_patch.json last, after every patch.
    #   Note: it thresholds every slice, which crashes on a completely blank slice with the
    #   old scikit-image miracl runs with ("threshold_otsu is expected to work with images
    #   having more than one color").
    #   Its patches are named patch_*, not out_patch_*, so miracl seg instance needs
    #   -g "patch_*.tiff" for them (but not for ACE folders, where patch_* are the raw images).
    #
    # miracl seg instance
    #   -i, --input_folder        required  ACE generated_patches/ folder (model output patches).
    #                                       Put -i before -o: -i resets -o to its default.
    #   -r, --raw_input_folder    required  raw TIFF slices; only used for image size, slice
    #                                       count and output slice names
    #   -o, --output_folder       required  labelled cell slices
    #   -c, --cpu-load            0.95      fraction of ALL the node's cores (not the Slurm allocation)
    #   -g, --glob_pattern        [A-Zo]*patch_*.tiff  which files in -i are model output
    #   -p, --percentage_brain_patch_skip  0.0  skip patches with less brain than this (0-1)
    #   --properties              area centroid bbox label  measurements saved per cell (always included)
    #   --no-stack                off       skip stacking; then no neuron_info_final.json is written
    #   -o only gets the cc_slices. The CC patches and neuron_info_final.json go to
    #   <-i folder>/cc_patches/, so they follow the patch folder, not -o. In this workflow:
    #     - binary slices: we cut them into patches inside --output_dir and pass that as -i,
    #       so cc_patches/ ends up in --output_dir too
    #     - ACE input: -i is seg_final/generated_patches, so cc_patches/ goes there,
    #       not into --output_dir
    #
    # miracl seg count_neurons
    #   -l, --lbl                 required  native-space atlas label slices (only *.tif is read)
    #   --neuron-info-dict        required  path to neuron_info_final.json
    #   --min-area                required  smallest object kept, in voxels
    #   --max-area                1000000   largest object kept, in voxels
    #   -o, --output              .         output folder for the CSV
    #   --hemi                    combined  combined or split; must match the registration labels
    #   --skip                    50        leave out cells centred in the first/last N slices
    #   -c, --cpu-load            0.3       fraction of ALL the node's cores
    #   -v, --verbose             off
    #   (waxholm-integration's version adds -a allen|waxholm and --voxel-size for density)
    
    # Required arguments
    required = parser.add_argument_group("required arguments")
    required.add_argument(
        "-s",
        "--seg_tiff_dir",
        required=True,
        help="Folder with the segmentation: binary TIFF slices (one per z-slice, cells > 0), "
        "or ACE's seg_final/generated_patches folder (out_patch_*.tiff)",
    )
    required.add_argument(
        "-l",
        "--label_tiff_dir",
        required=True,
        help="Folder with the atlas label slices registered to native space, one per raw slice "
        "and the same size (e.g. reg_final/annotation_hemi_combined_25um_tiff_clar from "
        "`miracl flow ace`)",
    )
    required.add_argument(
        "-o",
        "--output_dir",
        required=True,
        help="Output folder for the per-region count CSV and the intermediate files "
        "(labelled cell slices and cell info JSON)",
    )

    parser.add_argument(
        "--min-area",
        type=int,
        default=0,
        help="Smallest object counted as a cell, in voxels (default: %(default)s)",
    )
    parser.add_argument(
        "--max-area",
        type=int,
        default=1000000,
        help="Largest object counted as a cell, in voxels (default: %(default)s)",
    )
    parser.add_argument(
        "--skip",
        type=int,
        default=50,
        help="Leave out cells centred in the first and last N slices, which are often poor "
        "quality (default: %(default)s)",
    )
    parser.add_argument(
        "--hemi",
        choices=["combined", "split"],
        default="combined",
        help="Atlas labels with both hemispheres combined or split; must match the labels "
        "from registration (default: %(default)s)",
    )

    parser.add_argument("-h", "--help", action="help", help="Show this help message and exit")
    return parser


def main(args):
    # Unpack the arguments
    # argparse gives strings; Path lets us join paths with /
    seg_tiff_dir = Path(args.seg_tiff_dir)
    label_tiff_dir = Path(args.label_tiff_dir)
    output_dir = Path(args.output_dir)

    print("Running the count cells workflow!")
    print("The following parameters will be used:\n")
    print(f"  Segmentation tiff folder: {seg_tiff_dir}")
    print(f"  Label tiff folder:        {label_tiff_dir}")
    print(f"  Output folder:            {output_dir}")
    print(f"  Min / max cell size:      {args.min_area} / {args.max_area} voxels")
    print(f"  Slices skipped at ends:   {args.skip}")
    print(f"  Hemispheres:              {args.hemi}")

    # -c is a fraction of ALL the node's cores; this uses only the cores Slurm gave the job
    cpu_load = len(os.sched_getaffinity(0)) / os.cpu_count()
    cc_slices_dir = output_dir / "cc_slices"

    # Check if neuron_info_final.json exists; if it does not, run miracl seg instance
    patch_dir = output_dir / "generated_patches"  # generate_patch_main always writes into this subfolder
    neuron_info_json = patch_dir / "cc_patches" / "neuron_info_final.json"
    if not neuron_info_json.is_file():
        # Cut the segmentation slices into 512³ patches, unless that was already done.
        # percentage_brain_patch.json is written last, after every patch, so a run that
        # crashed partway has no JSON and gets redone. For ACE output (output_dir = seg_final)
        # ACE already wrote it, so this is skipped.
        patches_done = patch_dir / "percentage_brain_patch.json"
        if patches_done.is_file():
            print(f"Found patches in {patch_dir}; skipping patch generation")
        else:
            ace_generate_patch.generate_patch_main(str(seg_tiff_dir), str(output_dir))

        # Run miracl seg instance
        instance_args = miracl_instance_segmentation_parser.MIRACLInstanceSegParser().parsefn().parse_args([
            "-i", str(patch_dir),       # the 512³ patches; must come before -o
            "-r", str(label_tiff_dir),  # only used for image size, slice count and slice names
            "-o", str(cc_slices_dir),   # labelled cell slices
            "-c", str(cpu_load),        # fraction of all the node's cores; this uses the Slurm allocation
            # "-g", glob_pattern,
        ])
        miracl_instance_segmentation_interface.main(args=instance_args)
    else:
        print(f"Found {neuron_info_json}; skipping instance segmentation")

    # Next, run miracl seg count_neurons
    # Stop with a clear message if instance segmentation didn't write the JSON
    if not neuron_info_json.is_file():
        raise FileNotFoundError(f"Instance segmentation did not write {neuron_info_json}")

    # Always rerun counting, so a changed --min-area, --max-area, --skip or --hemi takes effect
    count_args = miracl_seg_count_neurons_json.parsefn().parse_args([
        "-l", str(label_tiff_dir),          # native-space atlas label slices
        "--neuron-info-dict", str(neuron_info_json),
        "--min-area", str(args.min_area),   # smallest object counted, in voxels
        "--max-area", str(args.max_area),   # largest object counted, in voxels
        "--skip", str(args.skip),           # leave out cells in the first/last N slices
        "--hemi", args.hemi,                # combined or split
        "-o", str(output_dir),              # CSV goes here
        "-c", str(cpu_load),
    ])
    miracl_seg_count_neurons_json.main(count_args)

if __name__ == "__main__":
    main(parsefn().parse_args())
