#!/usr/bin/env python
# PYTHON_ARGCOMPLETE_OK
# coding: utf-8

import argcomplete
import os
import sys
import argparse
import logging
from pathlib import Path

# logging.basicConfig(format='%(asctime)15s - %(levelname)s - %(message)s', level=logging.DEBUG)
# logger = logging.getLogger()

from miracl.flow import cli_flow
from miracl.reg import cli_reg
from miracl.seg import cli_seg
from miracl.conv import cli_conv
from miracl.connect import cli_connect
from miracl.lbls import cli_lbls
from miracl.sta import cli_sta
from miracl.stats import cli_stats
from miracl.utilfn import cli_utilfn

from miracl.utilfn import depends_manager


def run_flow(parser, args):
    cli_flow.main()


def run_reg(parser, args):
    cli_reg.main()


def run_seg(parser, args):
    cli_seg.main()


def run_io(parser, args):
    cli_conv.main()


def run_connect(parser, args):
    cli_connect.main()


def run_lbls(parser, args):
    cli_lbls.main()


def run_sta(parser, args):
    cli_sta.main()


def run_stats(parser, args):
    cli_stats.main()


def run_utils(parser, args):
    cli_utilfn.main()


def get_parser():
    parser = argparse.ArgumentParser()
    subparsers = parser.add_subparsers()

    # connect
    connect_parser = cli_connect.get_parser()
    parser_connect = subparsers.add_parser(
        "connect",
        parents=[connect_parser],
        add_help=False,
        help="connectivity functions",
    )

    parser_connect.set_defaults(func=run_connect)

    # conv
    io_parser = cli_conv.get_parser()
    parser_io = subparsers.add_parser(
        "conv", parents=[io_parser], add_help=False, help="conversion functions"
    )

    parser_io.set_defaults(func=run_io)

    # flow
    flow_parser = cli_flow.get_parser()
    parser_flow = subparsers.add_parser(
        "flow", parents=[flow_parser], add_help=False, help="workflows to run"
    )

    parser_flow.set_defaults(func=run_flow)

    # lbls
    lbls_parser = cli_lbls.get_parser()
    parser_lbls = subparsers.add_parser(
        "lbls",
        parents=[lbls_parser],
        add_help=False,
        help="label manipulation functions",
    )

    parser_lbls.set_defaults(func=run_lbls)

    # reg
    reg_parser = cli_reg.get_parser()
    parser_reg = subparsers.add_parser(
        "reg", parents=[reg_parser], add_help=False, help="registration functions"
    )

    parser_reg.set_defaults(func=run_reg)

    # seg
    seg_parser = cli_seg.get_parser()
    parser_seg = subparsers.add_parser(
        "seg", parents=[seg_parser], add_help=False, help="segmentation functions"
    )

    parser_seg.set_defaults(func=run_seg)

    # sta
    sta_parser = cli_sta.get_parser()
    parser_sta = subparsers.add_parser(
        "sta",
        parents=[sta_parser],
        add_help=False,
        help="structure tensor analysis functions",
    )

    parser_sta.set_defaults(func=run_sta)

    # stats
    stats_parser = cli_stats.get_parser()
    parser_stats = subparsers.add_parser(
        "stats", parents=[stats_parser], add_help=False, help="statistical functions"
    )

    parser_stats.set_defaults(func=run_stats)

    # utils
    utils_parser = cli_utilfn.get_parser()
    parser_utils = subparsers.add_parser(
        "utils", parents=[utils_parser], add_help=False, help="utility functions"
    )

    parser_utils.set_defaults(func=run_utils)

    return parser


def main(args=None):
    """Main command line interface (CLI) call. Parse all arguments, perform required action.
    If no commands are passed, return to GUI."""
    if args is None:
        args = sys.argv[1:]

    # set miracl home
    if "MIRACL_HOME" not in os.environ:
        cli_file = os.path.realpath(__file__)
        miracl_dir = Path(cli_file).parents[0]
        os.environ["MIRACL_HOME"] = "%s" % miracl_dir

    # Temporary bridge for MAPL3 integration in CLI parser
    # This will be removed once we switch to MIRACL V2
    if list(args[:2]) == ["flow", "mapl3"]:
        import subprocess

        executor = "/code/miracl/system/pipelines/executors/mapl3_execute.py"
        with depends_manager.add_paths():
            completed = subprocess.run([sys.executable, executor, *args[2:]])
        sys.exit(completed.returncode)

    parser = get_parser()
    argcomplete.autocomplete(parser)
    args = parser.parse_args(args)

    with depends_manager.add_paths():
        args.func(parser, args)


if __name__ == "__main__":
    main()
