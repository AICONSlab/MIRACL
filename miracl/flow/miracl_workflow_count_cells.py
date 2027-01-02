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

    # Arguments of the steps this workflow runs (waxholm-integration versions):
    #
    # Input: patches are looked for in <output_dir>/generated_patches.
    #   - binary slices (-g "patch_*.tiff"): any -o; -s is cut into patches there first
    #   - ACE output (default -g): pass -o seg_final. Its generated_patches/ already has the
    #     model's patches and percentage_brain_patch.json, so cutting is skipped and -s is
    #     not used
    #
    # ace_generate_patch.generate_patch_main(input_folder, output_folder)
    #   Only called if <output_dir>/generated_patches/percentage_brain_patch.json is missing. A Python function. Both arguments are required, positional strings; there
    #   are no optional arguments (the 512 patch size is hard-coded).
    #   input_folder              required  folder of TIFF slices (*.tif/*.tiff, not subfolders),
    #                                       sorted by name, so slice numbers need leading zeros;
    #                                       stops with FileNotFoundError if there are none
    #   output_folder             required  patches go to <output_folder>/generated_patches/
    #   Writes patch_<z>_<n>.tiff (512³, zero-padded at the far edges, same data type as the
    #   slices, zlib-compressed), then percentage_brain_patch.json after every patch, so the
    #   JSON also marks that patch generation finished. Blank slices are fine: they get an
    #   empty brain mask instead of an Otsu threshold. For binary slices the "brain %" in the
    #   JSON is really the % of cell voxels, so don't use miracl seg instance -p on them.
    #   Its patches are named patch_*, not out_patch_*, so miracl seg instance needs
    #   -g "patch_*.tiff" for them (but not for ACE folders, where patch_* are the raw images).
    #
    # miracl seg instance
    #   -i, --input_folder        required  folder of 512³ patches (ours, or ACE's generated_patches/).
    #                                       Put -i before -o: -i resets -o to its default.
    #   -r, --raw_input_folder    required  any folder of full-size slices; only used for image
    #                                       size, slice count and output slice names (we pass -l)
    #   -o, --output_folder       required  labelled cell slices (uint32 IDs, so they don't wrap)
    #   -c, --cpu-load            0.95      fraction of ALL the node's cores (not the Slurm allocation)
    #   -g, --glob_pattern        [A-Zo]*patch_*.tiff  which files in -i hold the cells; set with
    #                                       this workflow's -g ("patch_*.tiff" for binary slices)
    #   -p, --percentage_brain_patch_skip  0.0  skip patches with less brain than this (0-1);
    #                                       above 0 it reads percentage_brain_patch.json
    #   --properties              area centroid bbox label  measurements saved per cell (always included)
    #   --no-stack                off       skip stacking; then no neuron_info_final.json is written
    #   --voxel-size X Y Z        off       so each cell's shape (elongation, surface area,
    #                                       sphericity) is in um (we pass ours); without
    #                                       it voxels count as cubes. Shape is only measured here, so
    #                                       an old neuron_info_final.json has none: delete it to redo
    #   -o only gets the cc_slices. The CC patches and neuron_info_final.json go to
    #   <-i folder>/cc_patches/, so they follow the patch folder, not -o. In this workflow:
    #     - binary slices: we cut them into patches inside --output_dir and pass that as -i,
    #       so cc_patches/ ends up in --output_dir too
    #     - ACE input: -o is seg_final, so -i is seg_final/generated_patches and cc_patches/
    #       goes there
    #
    # miracl seg count_neurons
    #   -l, --lbl                 required  native-space atlas label slices (only *.tif is read)
    #   --neuron-info-dict        required  path to neuron_info_final.json
    #   --min-area                required  smallest object kept, in voxels
    #   --max-area                1000000   largest object kept, in voxels
    #   -o, --output              .         output folder for the CSV
    #   -a, --atlas               allen     allen or waxholm: which region table names the labels
    #   --hemi                    combined  combined or split; must match the registration labels.
    #                                       Allen only, ignored for Waxholm
    #   --voxel-size X Y Z        off       voxel size of the label slices in um; adds region
    #                                       volume (mm³) and density (cells/mm³) columns
    #   --skip                    50        leave out cells centred in the first/last N slices
    #   --sort-by                 density   row order of the CSV: density, count or id;
    #                                       density falls back to count without --voxel-size
    #   -c, --cpu-load            0.3       fraction of ALL the node's cores
    #   -v, --verbose             off
    #   Writes segmentation_features_ara_labels_<hemi>.csv (Allen) or
    #   segmentation_features_waxholm_labels_sort.csv (Waxholm), plus
    #   neuron_info_final_with_label.json, into -o.
    
    # Required arguments
    required = parser.add_argument_group("required arguments")
    required.add_argument(
        "-s",
        "--seg_tiff_dir",
        required=True,
        help="Folder of binary segmentation TIFF slices (one per z-slice, cells > 0). "
        "Not used for ACE output (see -o)",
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
        help="Output folder for the intermediate files (patches, labelled cell slices and "
        "cell info JSON) and, unless --counts_dir is given, the per-region count CSV. For ACE output, use the "
        "seg_final folder, which already holds the patches",
    )
    required.add_argument(
        "-a", 
        "--atlas",
        choices=["allen", "waxholm"],
        required=True,
        help="Atlas the label slices come from",
    )

    # Optional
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
        "from registration (default: %(default)s). Allen only; ignored for Waxholm.",
    )
    parser.add_argument(
        "-g",
        "--glob_pattern",
        default="[A-Zo]*patch_*.tiff",
        help="Which patch files hold the cells, passed to miracl seg instance -g. "
        "The default picks ACE's model output (out_patch_*); use patch_*.tiff for "
        "binary slices (default: %(default)s)",
    )
    parser.add_argument(
        "--voxel-size",
        type=float, nargs=3, metavar=("X", "Y", "Z"),
        default=None,
        help="Voxel size of the label slices in um; adds region volume (mm³) and "
        "density (cells/mm³) columns (default: off)",
    )
    parser.add_argument(
        "--counts_dir",
        default=None,
        help="Folder for the count CSV and neuron_info_final_with_label.json, e.g. one per "
        "label set when counting the same cells against several registrations "
        "(default: --output_dir)",
    )
    parser.add_argument(
        "--sort-by",
        choices=["density", "count", "id"],
        default="density",
        help="Row order of the count CSV: density or count (highest first) or id (label ID, "
        "lowest first; rows line up across CSVs). density needs --voxel-size, otherwise "
        "count is used (default: %(default)s)",
    )

    parser.add_argument("-h", "--help", action="help", help="Show this help message and exit")
    return parser


def main(args):
    # Unpack the arguments
    # argparse gives strings; Path lets us join paths with /
    seg_tiff_dir = Path(args.seg_tiff_dir)
    label_tiff_dir = Path(args.label_tiff_dir)
    output_dir = Path(args.output_dir)
    # The patches and cells only depend on the segmentation, so they stay in output_dir;
    # the counts depend on the labels too, so they can go somewhere else
    counts_dir = Path(args.counts_dir) if args.counts_dir else output_dir

    print("Running the count cells workflow!")
    print("The following parameters will be used:\n")
    print(f"  Segmentation tiff folder: {seg_tiff_dir}")
    print(f"  Label tiff folder:        {label_tiff_dir}")
    print(f"  Output folder:            {output_dir}")
    print(f"  Counts folder:            {counts_dir}")
    print(f"  Min / max cell size:      {args.min_area} / {args.max_area} voxels")
    print(f"  Slices skipped at ends:   {args.skip}")
    print(f"  Hemispheres:              {args.hemi}")
    print(f"  Atlas:                    {args.atlas}")
    print(f"  Voxel size (um):          {args.voxel_size}")
    print(f"  CSV sorted by:            {args.sort_by}")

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
            "-g", args.glob_pattern,    # which files in -i hold the cells
        ] + (
            # so cell shape (elongation) is measured in um
            ["--voxel-size"] + [str(v) for v in args.voxel_size] if args.voxel_size else []
        ))
        miracl_instance_segmentation_interface.main(args=instance_args)
    else:
        print(f"Found {neuron_info_json}; skipping instance segmentation")

    # Next, run miracl seg count_neurons
    # Stop with a clear message if instance segmentation didn't write the JSON
    if not neuron_info_json.is_file():
        raise FileNotFoundError(f"Instance segmentation did not write {neuron_info_json}")

    # Always rerun counting, so a changed --min-area, --max-area, --skip, --hemi, --atlas,
    # --voxel-size or --sort-by takes effect. Build the argument list first, then parse it below
    count_argv = [
        "-l", str(label_tiff_dir),          # native-space atlas label slices
        "--neuron-info-dict", str(neuron_info_json),
        "--min-area", str(args.min_area),   # smallest object counted, in voxels
        "--max-area", str(args.max_area),   # largest object counted, in voxels
        "--skip", str(args.skip),           # leave out cells in the first/last N slices
        "--hemi", args.hemi,                # combined or split (Allen only)
        "-o", str(counts_dir),              # CSV goes here
        "-c", str(cpu_load),
        "-a", args.atlas,                   # allen or waxholm
        "--sort-by", args.sort_by,          # row order of the CSV
    ]
    # --voxel-size takes 3 values, so only add it when it was given
    if args.voxel_size is not None:
        count_argv += ["--voxel-size"] + [str(v) for v in args.voxel_size]
    count_args = miracl_seg_count_neurons_json.parsefn().parse_args(count_argv)
    miracl_seg_count_neurons_json.main(count_args)

if __name__ == "__main__":
    main(parsefn().parse_args())
