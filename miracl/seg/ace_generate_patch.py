"""
This code is written by Ahmadreza Attarpour, a.attarpour@mail.utoronto.ca
Modified by Spencer Gable-Cook, spencer.gable-cook@sri.utoronto.ca, for the Waxholm atlas.

This code zero pad images, and create normalized image batches with specific
size (512x512x512). It saves batches in ZYX order with naming of
batch_"part one according to slices"_"batch number". E.g., if we have 2100
slices and we choose 512 for the depth of our stack, it produces 4 different
stack in depth, which first number in naming is representative of this number.
The second number is associated to the number of stack in X and Y.

input:
    1) a directory containing .tiff light sheet image corresponding to depth
    2) a directory for saving the generated image patches
output:
    Image patches with the size of 512x512x512

"""

#######################################
# import libraries
#######################################

import os
import numpy as np
from math import floor
import tifffile
from pathlib import Path
import logging
from skimage.filters import threshold_otsu
from scipy.ndimage import binary_fill_holes
import json
import argparse
import sys

logger = logging.getLogger(__name__)
logger.setLevel(logging.DEBUG)

def parsefn():
    parser = argparse.ArgumentParser(description="ACE Finetune Model")
    parser.add_argument(
        "-i",
        "--input_dir",
        help="input directory",
        type=str,
        required=True
    )
    parser.add_argument(
        "-o",
        "--output_dir",
        help="output directory",
        type=str,
        required=True
    )

    return parser


#######################################
# inputs
#######################################

def generate_patch_main(input_folder, output_folder):
    input_path = input_folder
    output_path = Path(output_folder)
    output_dir_subfolder = "generated_patches"

    print("\nGenerating patches!")
    print(f"input_path = {input_path}")
    print(f"output_path = {output_path}")

    # input_path = args.input_folder
    # output_path = args.output_folder
    #######################################
    # create and saved patches
    #######################################

    # function to the windowing
    def blockshaped(arr, nrows, ncols):
        """
        Return an array of shape (n, nrows, ncols) where
        n * nrows * ncols = arr.size
        If arr is a 2D array, the returned array should look like n subblocks with
        each subblock preserving the "physical" layout of arr.
        """
        h, w = arr.shape
        assert h % nrows == 0, "{} rows is not evenly divisble by {}".format(h, nrows)
        assert w % ncols == 0, "{} cols is not evenly divisble by {}".format(w, ncols)
        return (
            arr.reshape(h // nrows, nrows, -1, ncols)
            .swapaxes(1, 2)
            .reshape(-1, nrows, ncols)
        )

    # batch size will be 512 * 512 * 512
    batch_size = 512

    print(f"  \nSubject: {input_path} has been found!")

    img_list_name = []

    with os.scandir(input_path) as entries:
        for entry in entries:
            if entry.is_file() and entry.name.lower().endswith((".tif", ".tiff")):
                img_list_name.append(entry.name)

    img_list_name.sort()

    # Stop early if there are no slices
    if not img_list_name:
        raise FileNotFoundError(f"No .tif/.tiff slices found in {input_path}")

    # create equal size image slices for third dimension of batch - the last stack might have size of less than batch_size
    stack_index_img = [
        img_list_name[x: x + batch_size]
        for x in range(0, len(img_list_name), batch_size)
    ]

    percentage_brain_patch = {}
    for idx1, stack in enumerate(stack_index_img):
        img_list = []
        brain_voxels = 0  # brain voxels in each patch of this stack, summed over its slices

        print(f"  \nProcessing image slices for Z-dim...\n")
        for idx2, file in enumerate(stack):
            print("  Slice: ", file)
            fname_input_img = os.path.join(input_path, file)
            # tifffile returns the stored values and ignores any colour table. skimage 0.14's
            # io.imread applies it, so e.g. a mask Fiji saved with an inverted LUT came back
            # as inverted RGB (H, W, 3)
            img = tifffile.imread(fname_input_img)
            if img.ndim != 2:
                raise ValueError(
                    f"{file}: expected a single-channel 2D slice, got shape {img.shape}"
                )
            # 1-bit masks come in as bool: tifffile can't compress 1-bit patches ("cannot
            # compress bilevel image") and Otsu warns on bool. 0/255 uint8 gives the same cells,
            # since instance segmentation counts any non-zero voxel; other dtypes (e.g. ACE's
            # raw intensities) are left as they are
            if img.dtype == np.bool_:
                img = img.astype(np.uint8) * 255

            # create a brain mask for the img. Otsu fails on a slice that is all one value
            # (e.g. a blank slice of a binary segmentation), so those get an empty mask
            if img.min() == img.max():
                img_binary = np.zeros(img.shape, dtype=np.bool_)
            else:
                img_binary = binary_fill_holes(img > threshold_otsu(img))

            # check if the img needs zero padding
            if (img.shape[0] % batch_size) != 0:
                img_height = (floor(img.shape[0] / batch_size) + 1) * batch_size
            else:
                img_height = img.shape[0]

            if (img.shape[1] % batch_size) != 0:
                img_width = (floor(img.shape[1] / batch_size) + 1) * batch_size
            else:
                img_width = img.shape[1]

            img_padding = np.zeros((img_height, img_width), dtype=img.dtype)
            img_padding[: img.shape[0], : img.shape[1]] = img

            batch_arr_img = blockshaped(img_padding, batch_size, batch_size)

            img_list.append(batch_arr_img)

            img_padding_binary = np.zeros((img_height, img_width), dtype=np.bool_)
            img_padding_binary[: img.shape[0], : img.shape[1]] = img_binary
            brain_voxels = brain_voxels + blockshaped(
                img_padding_binary, batch_size, batch_size
            ).sum(axis=(1, 2))

        img_batch = np.stack(img_list, axis=1)

        # save each data with size of 512 * 512 * 512
        print(
            f" \nSaving patches for Z-dim to '{output_path}/{output_dir_subfolder}/'..."
        )

        # Create output directory if it does not exist
        output_dir_img = Path(output_path) / output_dir_subfolder
        if not output_dir_img.is_dir():
            output_dir_img.mkdir(parents=True)
            print(f"output_dir: {output_dir_img}")
        
        for i in range(img_batch.shape[0]):
            img_batch_single = img_batch[i, :, :, :]

            file_img = "patch_" + str(idx1) + "_" + str(i) + ".tiff"

            fname_output_img = os.path.join(output_dir_img, file_img)

            # check if the image depth is less than 512 and zero-pad
            if img_batch_single.shape[0] < batch_size:
                img_batch_single = np.pad(
                    img_batch_single,
                    ((0, batch_size - img_batch_single.shape[0]), (0, 0), (0, 0)),
                    mode="constant",
                    constant_values=0,
                )
            
            # check the image width is less than 512 and zero-pad
            if img_batch_single.shape[1] < batch_size:
                img_batch_single = np.pad(
                    img_batch_single,
                    ((0, 0), (0, batch_size - img_batch_single.shape[1]), (0, 0)),
                    mode="constant",
                    constant_values=0,
                )
            
            # check the image width is less than 512 and zero-pad
            if img_batch_single.shape[2] < batch_size:
                img_batch_single = np.pad(
                    img_batch_single,
                    ((0, 0), (0, 0), (0, batch_size - img_batch_single.shape[2])),
                    mode="constant",
                    constant_values=0,
                )


            # Lossless zlib: patches keep the input's data type and compress well (lots of background)
            # tifffile.imread decodes transparently
            tifffile.imwrite(
                fname_output_img,
                img_batch_single,#.astype("uint8"),
                compression="zlib",
                metadata={
                    "DimensionOrder": "ZYX",
                    "SizeC": 1,
                    "SizeT": 1,
                    "SizeX": batch_size,
                    "SizeY": batch_size,
                    "SizeZ": batch_size,
                },
            )

            percentage_brain_patch[file_img] = 100 * brain_voxels[i] / (batch_size**3)

    # save percentage of brain in each patch as json. Written after every patch, so it
    # also marks that patch generation finished
    with open(output_path / output_dir_subfolder / "percentage_brain_patch.json", "w") as f:
        json.dump(percentage_brain_patch, f, indent=4)
    
    print(
        f"  \nIn total, {len(percentage_brain_patch)} patches have been saved to '{output_path}/{output_dir_subfolder}/'!"
    )

    logging.debug("generate_patch_main called")

    gen_patch_folder = output_path / output_dir_subfolder
    return gen_patch_folder

def main(args):
    # args is already parsed (by cli_seg, or by __main__ below). Don't call parse_args() here:
    # it would re-read the whole command line, including "seg ace_generate_patch"
    print(args)
    print("ACE generating patches!!! :)")
    input_dir = args.input_dir
    output_dir = args.output_dir
    print("calling main function")
    generate_patch_main(input_folder=input_dir, output_folder=output_dir)

if __name__ == "__main__":
    print("in main function")
    main(parsefn().parse_args())
