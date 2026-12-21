import argparse
import os
import subprocess
import sys

from miracl.flow import miracl_workflow_ace_interface, miracl_workflow_count_cells
from miracl.flow.miracl_workflow_ace_parser import ACEWorkflowParser


def run_reg_clar(parser, args):
    miracl_home = os.environ["MIRACL_HOME"]
    args = vars(args)

    if sys.argv[-2] == "flow" and sys.argv[-1] == "reg_clar":
        subprocess.Popen(
            "%s/flow/miracl_workflow_registration_clarity-allen.sh" % miracl_home,
            shell=True,
        )
    else:
        if args["help"]:
            subprocess.Popen(
                "%s/flow/miracl_workflow_registration_clarity-allen.sh -h"
                % miracl_home,
                shell=True,
            )
        else:
            bash_args = '-f %s -n "%s" -r "%s"' % (
                args["folder"],
                args["conv_opts"][0],
                args["reg_opts"][0],
            )

            print(
                "Running CLARITY to Allen registration workflow with the following arguments: \n"
                "miracl_workflow_registration_clarity-allen.sh %s " % bash_args
            )

            subprocess.check_call(
                "%s/flow/miracl_workflow_registration_clarity-allen.sh %s"
                % (miracl_home, bash_args),
                shell=True,
                stderr=subprocess.STDOUT,
            )


def run_seg(parser, args):
    miracl_home = os.environ["MIRACL_HOME"]
    args = vars(args)

    if sys.argv[-2] == "flow" and sys.argv[-1] == "seg":
        subprocess.Popen(
            "%s/flow/miracl_workflow_segmentation_clarity.sh" % miracl_home, shell=True
        )
    else:
        if args["help"]:
            subprocess.Popen(
                "%s/flow/miracl_workflow_segmentation_clarity.sh -h" % miracl_home,
                shell=True,
            )
        else:
            bash_args = '-f %s -t %s -v %s -s "%s" -e "%s"' % (
                args["folder"],
                args["type"],
                args["vox_res"],
                args["seg_opts"][0],
                args["ext_opts"][0],
            )

            subprocess.check_call(
                "%s/flow/miracl_workflow_segmentation_clarity.sh %s"
                % (miracl_home, bash_args),
                shell=True,
                stderr=subprocess.STDOUT,
            )


def run_sta(parser, args):
    miracl_home = os.environ["MIRACL_HOME"]
    args = vars(args)

    if sys.argv[-2] == "flow" and sys.argv[-1] == "sta":
        subprocess.Popen("%s/flow/miracl_workflow_sta.sh" % miracl_home, shell=True)
    else:
        if args["help"]:
            subprocess.Popen(
                "%s/flow/miracl_workflow_sta.sh -h" % miracl_home, shell=True
            )
        else:
            bash_args = (
                "-f %s -o %s -l %s -r %s -m %s -g %s -k %s -a %s -d %s -c %s --out_dir %s -b %s -u %s -s %s -n %s -p %s -x %s -z %s --downz %s --dilationfx %s --dilationfy %s --dilationfz %s --rk %s"
                % (
                    args["folder"],
                    args["out_nii"],
                    args["seed_label"],
                    args["clar_reg"],
                    args["hemi"],
                    args["dog"],
                    args["sigma"],
                    args["angle"],
                    args["down"],
                    args["chan"],
                    args["out_dir"],
                    args["brain_mask"],
                    args["lbl_mask"],
                    args["step_length"],
                    args["chan_num"],
                    args["chan_pre"],
                    args["vx"],
                    args["vz"],
                    args["downz"],
                    args["dilationfx"],
                    args["dilationfy"],
                    args["dilationfz"],
                    args["rk"],
                )
            )

            subprocess.check_call(
                "%s/flow/miracl_workflow_sta.sh %s" % (miracl_home, bash_args),
                shell=True,
                stderr=subprocess.STDOUT,
            )


def run_mul(parser, args):
    miracl_home = os.environ["MIRACL_HOME"]
    args = vars(args)

    if args["help"]:
        subprocess.Popen(
            "%s/flow/miracl_workflow_multiple_mice.sh -h" % miracl_home, shell=True
        )
    else:
        bash_args = '-st %s -sc %s -id %s -opt "%s" -nj %s -tj %s' % (
            args["smod"],
            args["sname"],
            args["in_dir"],
            args["fopts"][0],
            args["mnum"],
            args["stime"],
        )

        subprocess.check_call(
            "%s/flow/miracl_workflow_multiple_mice.sh %s" % (miracl_home, bash_args),
            shell=True,
            stderr=subprocess.STDOUT,
        )


# def run_ace(parser, args):
#     # if sys.argv[-2] == "flow" and sys.argv[-1] == "ace":
#     #     from miracl.flow.ace_gui import miracl_workflow_ace_gui_controller
#     #     miracl_workflow_ace_gui_controller.main()
#     # else:
#     venv_python = "/venvs/mapl3-skeletonization/.venv/bin/python3.11"
#     project_root = "/code"
#     # Create the environment for the subprocess
#     my_env = os.environ.copy()
#     my_env["PYTHONPATH"] = project_root
#     # Run the command
#     _ = subprocess.run(
#       # [venv_python, "-c", "from miracl.flow.miracl_workflow_ace_interface import main; main(args)"],
#       # [venv_python, "-m", "miracl.flow.miracl_workflow_ace_interface"],
#         [venv_python, "-m", "miracl.flow.miracl_workflow_ace_interface", "--single", "/test_data/Ex_561_Em_600_stitched/", "--sa_output_folder", "/output_dir", "--sa_model_type", "unet", "--rca_orient_code", "ARI", "--sa_resolution", "3.5", "3.5", "4.0", "--ctn_down", "10", "--rca_voxel_size", "25", "--ctn_channame", "Signal", "--sa_batch_size", "2"],
# 
#         #[venv_python, "--version"],
#         env=my_env,
#         capture_output=False,  # This captures stdout and stderr so they don't just print to terminal
#         text=True             # This makes the output readable strings instead of bytes
#     )
#     # miracl_workflow_ace_interface.main(args)
# 

def run_ace(parser, args):
    # ACE runs in the uv venv built in the Dockerfile (/venvs/ace-env)
    venv_python = "/venvs/ace-env/.venv/bin/python3.11"
    project_root = "/code"

    my_env = os.environ.copy()
    my_env["PYTHONPATH"] = project_root

    # Reconstruct CLI args
    cli_args = sys.argv[3:]  # skip "miracl flow ace"

    result = subprocess.run(
        [venv_python, "-m", "miracl.flow.miracl_workflow_ace_interface"] + cli_args,
        env=my_env,
    )

    # pass the workflow's exit code on, so a crash shows up as a failure
    # (e.g. FAILED in Slurm) instead of a silent success
    if result.returncode != 0:
        sys.exit(result.returncode)


def run_count_cells(parser, args):
    # Runs in the same Python as `miracl seg instance` and `miracl seg count_neurons`
    miracl_workflow_count_cells.main(args)


def get_parser():
    parser = argparse.ArgumentParser()
    subparsers = parser.add_subparsers()

    # reg_clarity
    parser_regclar = subparsers.add_parser(
        "reg_clar",
        add_help=False,
        help="whole-brain clarity registration to Allen atlas",
    )
    parser_regclar.add_argument(
        "-f", "--folder", metavar="", help="input registration folder"
    )
    parser_regclar.add_argument(
        "-n", "--conv_opts", nargs="+", metavar="", help="file conversion options"
    )
    parser_regclar.add_argument(
        "-r", "--reg_opts", nargs="+", metavar="", help="registration options"
    )
    parser_regclar.add_argument("-h", "--help", action="store_true")

    parser_regclar.set_defaults(func=run_reg_clar)

    # sta
    parser_sta = subparsers.add_parser(
        "sta", add_help=False, help="Structure Tensor Analysis (STA)"
    )
    parser_sta.add_argument("-f", "--folder", metavar="", help="input folder")
    parser_sta.add_argument("-o", "--out_nii", metavar="", help="output nifti")
    parser_sta.add_argument(
        "-l",
        "--seed_label",
        metavar="",
        help="Seed label abbreviation (from Allen atlas ontology)",
    )
    parser_sta.add_argument(
        "-r", "--clar_reg", metavar="", help="CLARITY final registration folder"
    )
    parser_sta.add_argument("-m", "--hemi", metavar="", help="Labels hemi")
    parser_sta.add_argument(
        "-g", "--dog", metavar="", help="Derivative of Gaussian (dog) sigma"
    )
    parser_sta.add_argument(
        "-k", "--sigma", metavar="", help="Gaussian smoothing sigma"
    )
    parser_sta.add_argument(
        "-a", "--angle", metavar="", help="Tracking angle threshold"
    )
    parser_sta.add_argument("-d", "--down", metavar="", help="Downsample ratio")
    parser_sta.add_argument("-c", "--chan", metavar="", help="Output channel name")
    parser_sta.add_argument("--out_dir", metavar="", help="Output directory")
    parser_sta.add_argument("-b", "--brain_mask", metavar="", help="Brain mask")
    parser_sta.add_argument("-u", "--lbl_mask", metavar="", help="Seed mask")
    parser_sta.add_argument("-s", "--step_length", metavar="", help="Step length")
    parser_sta.add_argument(
        "-n", "--chan_num", metavar="", help="Extracting single channel"
    )
    parser_sta.add_argument("-p", "--chan_pre", metavar="", help="Channel prefix")
    parser_sta.add_argument("-x", "--vx", metavar="", help="Original res in x-z plane")
    parser_sta.add_argument("-z", "--vz", metavar="", help="Original thickness")
    parser_sta.add_argument("--downz", metavar="", help="Downsample in z")
    parser_sta.add_argument("--dilationfx", metavar="", help="Dilation factor x")
    parser_sta.add_argument("--dilationfy", metavar="", help="Dilation factor y")
    parser_sta.add_argument("--dilationfz", metavar="", help="Dilation factor z")
    parser_sta.add_argument("--rk", metavar="", help="rk2")
    parser_sta.add_argument("-h", "--help", action="store_true")

    parser_sta.set_defaults(func=run_sta)

    # seg
    parser_seg = subparsers.add_parser(
        "seg", add_help=False, help="CLARITY segmentation"
    )
    parser_seg.add_argument(
        "-f", "--folder", metavar="", help="input segmentation folder"
    )
    parser_seg.add_argument(
        "-t",
        "--type",
        metavar="",
        help="segmentation type: virus, cfos, sparse or nuclear",
    )
    parser_seg.add_argument("-v", "--vox_res", metavar="", help="voxel resolution/size")
    parser_seg.add_argument(
        "-s", "--seg_opts", nargs="+", metavar="", help="segmentation options"
    )
    parser_seg.add_argument(
        "-e", "--ext_opts", nargs="+", metavar="", help="feature extraction options"
    )
    parser_seg.add_argument("-h", "--help", action="store_true")

    parser_seg.set_defaults(func=run_seg)

    # mul
    parser_mul = subparsers.add_parser("mul", add_help=False, help="Run multiple mice")
    parser_mul.add_argument("-st", "--smod", metavar="", help="script module")
    parser_mul.add_argument("-sc", "--sname", metavar="", help="script name")
    parser_mul.add_argument(
        "-id", "--in_dir", metavar="", help="input directory with multiple mice data"
    )
    parser_mul.add_argument(
        "-opt", "--fopts", nargs="+", metavar="", help="input options for script to run"
    )
    parser_mul.add_argument(
        "-nj",
        "--mnum",
        metavar="",
        help="number of mice to run simultaneously - in parallel",
    )
    parser_mul.add_argument(
        "-tj",
        "--stime",
        metavar="",
        help="time for computer to sleep between parallel jobs",
    )
    parser_mul.add_argument("-h", "--help", action="store_true")

    parser_mul.set_defaults(func=run_mul)

    ace_parser = ACEWorkflowParser().parsefn()
    parser_ace = subparsers.add_parser(
        "ace",
        parents=[ace_parser],
        add_help=False,
        help="AI-based Cartography of Ensembles (ACE)",
        usage=ace_parser.usage,
        description=ace_parser.description,
        formatter_class=ace_parser.formatter_class,
    )
    parser_ace.set_defaults(func=run_ace)

    # count_cells
    count_cells_parser = miracl_workflow_count_cells.parsefn()
    parser_count_cells = subparsers.add_parser(
        miracl_workflow_count_cells.PROG_NAME,
        parents=[count_cells_parser],
        add_help=False,
        help="Count cells per atlas region from a segmentation",
        usage=count_cells_parser.usage,
        description=count_cells_parser.description,
        formatter_class=count_cells_parser.formatter_class,
    )
    parser_count_cells.set_defaults(func=run_count_cells)

    return parser


def main(args=None):
    if args is None:
        args = sys.argv[2:]

    parser = get_parser()
    args = parser.parse_args(args)
    args.func(parser, args)


if __name__ == "__main__":
    main()
