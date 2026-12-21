#!/usr/bin/env bash

# get version
function getversion() {
  ver=$(cat ${MIRACL_HOME}/version.txt)
  printf "\n MIRACL pipeline v$ver \n"
}

# help/usage function
function usage() {

  cat <<usage

	1) Registers CLARITY data (down-sampled images) to Allen Reference mouse brain atlas or Waxholm Reference rat brain atlas
	2) Warps atlas annotations to the original high-res CLARITY space
	3) Warps the higher-resolution CLARITY to atlas space

    For GUI

    Usage: miracl reg clar_allen
    -----

	For command-line / scripting

	Usage: miracl reg clar_allen -i [ input clarity nii ] -c [ clarity tiff stack ] -a [ atlas ] -o [ orient code ] -m [ hemi mirror ] -v [ labels vox ] -l [ input labels ] -s [ side if hemisphere ony ] -b [ olfactory buld included ]

    Example: miracl reg clar_allen -i reference_channel_05x_down.nii.gz -c LSFM_clar_tiff_chan1 -o ARS -m combined -v 25

    arguments (required):
        i.  input down-sampled clarity nii
            Preferably auto-fluorescence channel data (or Thy1_EYFP if no auto chan)
            file name should have "##x_down" like "05x_down" (meaning 5x downsampled)  -> ex. stroke13_05x_down_Ref_chan.nii.gz
            [this should be accurate as it is used for atlas label upsampling to clarity]
        c.  original clarity tiff folder (stack) - folder used as input to convert from tiff to nii 

    optional arguments:
        a.  atlas (default: allen)
            use 'allen' for mouse models and 'waxholm' atlas for rat models
            accepted inputs are: <allen> or <waxholm>
        r.  output (results) directory (default: working directory)
        o.  orient code (default: ARS)
            to orient nifti from original orientation to "standard/atlas" orientation
        l.  input atlas labels to warp (default: annotation_hemi_combined_10um.nii.gz)
            input labels could be at a different depth than default labels
            If l. is specified (m & v cannot be specified)
        t.  input custom atlas (for example for registering sections)
        f.  save mosaic figure (.png) of atlas labels registered to clarity (default: 1)
        T.  save tiff versions of the registered labels (default: 1)
            reg_final/*_clar_vox.tif & reg_final/*_tiff_clar/ (full-res slice stack), plus their
            intermediates in clar_<atlas>_reg/. Set to 0 to skip them; the nifti outputs are unaffected
        p.  if utilfn intensity correction already run, skip correction inside registration (default: 0)
        w.  warp high-res clarity to atlas space (default: 0)
        n.  chan # for extracting single channel from multiple channel data (default: none)
        x.  chan prefix (string before channel number in file name). ex: C00 (default: none)
        m.  hemisphere mirror (default: combined)
            warp Allen labels with hemisphere split (Left different than Right labels) or combined (L & R same labels / Mirrored)
            accepted inputs are: <split> or <combined>
        s.  side, if only registering a hemisphere instead of whole brain
            accepted inputs are: rh (right hemisphere) or lh (left)
        P.  percentile value for thresholding extreme values (default: 5)

    Allen atlas related arguments:
        v.  labels voxel size/Resolution in um (default: 10)
            accepted inputs are: 10, 25 or 50
        b.  olfactory bulb included in brain, binary option (default: 0 -> not included)
        K.  number of classes the multi-level (ANTs) Otsu threshold splits the intensity
            histogram into when creating the brain mask (default: 6)
            more classes = finer intensity steps to pick the brain/background cut from
        L.  lowest Otsu class kept in the brain mask - classes below it are dropped as
            background (default: 1, i.e. keep everything above the darkest class)
            raise it (e.g. 2 or 3) for a tighter mask that excludes dim//background
            signal, lower it for a more inclusive mask

    Waxholm atlas related arguments (the default values of 1 and 0 will create a
        binary mask using the Otsu method):
        I.  the pixel value assigned to voxels inside the selected region - that is, 
            the class below the Otsu threshold unless reversed (default: 1)
        O.  the pixel value assigned to voxels outside the selected region - above the 
            Otsu threshold unless reversed (default: 0)
        B.  number of bins used when computing the intensity histogram on which Otsu’s
            threshold is computed (default: 200)
        R.  morphological closing radius (in voxels) applied to the Otsu mask to bridge
            gaps/notches before hole-filling (default: 25)

	----------
	Main Outputs
        reg_final/clar_<atlas>_space.nii.gz: Clarity data in atlas reference space
        reg_final/clar_downsample_res(vox)um.nii.gz : Clarity data downsampled and oriented to "standard"
        reg_final/annotation_hemi_(hemi)_(vox)um_clar_downsample.nii.gz : Atlas labels registered to downsampled Clarity
        reg_final/annotation_hemi_(hemi)_(vox)um_clar_vox.tif : Atlas labels registered to oriented Clarity
        reg_final/annotation_hemi_(hemi)_(vox)um/lbls_clar_slice....tif : Tiff stack of Atlas labels registered to original (full-resolution) Clarity

        - To visualize results use: miracl reg check

        - Full resolution Allen/Waxholm labels in original clarity space (.tif) can be visualized using Fiji or Napari

    -----------------------------------
    registration based on ANTs
    -----------------------------------

usage
  getversion >&2

}

# Call help/usage function
if [[ "$1" == "-h" || "$1" == "--help" || "$1" == "-help" ]]; then

  usage >&2
  exit 1

fi

#----------

# check dependencies
echo ${MIRACL_HOME}
echo $(dirname "${MIRACL_HOME}")

if [[ -z ${MIRACL_HOME} ]]; then
  printf "\n ERROR: MIRACL not initialized .. please run init/setup_miracl.sh & rerun script \n"
  exit 1

fi

c3dpath=$(which c3d)
if [[ -z ${c3dpath} ]]; then
  printf "\n ERROR: c3d not initialized .. please setup miracl & rerun script \n"
  exit 1
fi

#----------

# Init atlas dir

atlasdir=$(dirname "${MIRACL_HOME}")/atlases
# atlasdir="/home/slollino/git/MIRACL_clarity_rat_registration/miracl/atlases"
printf "\n Using atlas directory: %s \n" "${atlasdir}"
channum="-999999"
chanprefix="-999999"
close_radius="-99999"
exportpath=""

# GUI for CLARITY input imgs

function choose_file_gui() {
  local openstr=$1
  local ftype=$2
  local _inpath=$3

  filepath=$("${MIRACL_HOME}"/conv/miracl_conv_file_folder_gui.py -f file -s "$openstr" -t "$ftype")

  filepath=$(echo "${filepath}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  eval "${_inpath}"="'$filepath'"

}

# Select Mode : GUI or script

if [[ "$#" -gt 1 ]]; then # $# > 1 means args are provided hence script mode is used

  printf "\n Running in script mode \n"

  while getopts ":i:c:r:o:a:m:v:l:f:p:t:w:b:s:n:x:I:O:B:P:R:e:T:" opt; do

    case "${opt}" in

    i)
      inclar="${OPTARG}"
      ;;

    c)
      orgclar="${OPTARG}"
      ;;

    r)
      work_dir="${OPTARG}"
      ;;

    o)
      ort="${OPTARG}"
      ;;

    a)
      atlas="${OPTARG}"
      ;;

    m)
      hemi="${OPTARG}"
      ;;

    v)
      vox="${OPTARG}"
      ;;

    l)
      lbls="${OPTARG}"
      ;;

    f)
      savefig="${OPTARG}"
      ;;

    p)
      prebias="${OPTARG}"
      ;;

    t)
      cust_atlas="${OPTARG}"
      ;;

    w)
      warphres="${OPTARG}"

      ;;
    b)
      bulb="${OPTARG}"
      ;;

    s)
      side="${OPTARG}"
      ;;

    n)
      channum="${OPTARG}"
      ;;

    x)
      chanprefix="${OPTARG}"
      ;;

    I)
      otsu_inside="${OPTARG}"
      ;;

    O)
      otsu_outside="${OPTARG}"
      ;;

    B)
      otsu_bins="${OPTARG}"
      ;;

    P)
      percentile_thr="${OPTARG}"
      ;;

    R)
      close_radius="${OPTARG}"
      ;;
    
    e)
      exportpath="${OPTARG}"
      ;;

    T)
      savetiff="${OPTARG}"
      ;;

    *)
      usage
      ;;

    esac

  done

  # check required input arguments

  if [[ -z ${inclar} ]]; then
    usage
    echo "ERROR: < -i => input down-sampled clarity nii> not specified"
    exit 1
  fi

  if [[ -z ${orgclar} ]]; then
    usage
    echo "ERROR: < -c => input clarity tiff folder> not specified"
    exit 1
  fi

else

  # call gui if no arguments are provided i.e. miraclGUI

  printf "\n No inputs given ... running in GUI mode \n"

  printf "\n Reading input data \n"

  #choose_file_gui "Down-sampled auto-fluorescence (or Thy1) channel" "*.nii *.nii.gz" inclar

  # options gui
  opts=$("${MIRACL_HOME}"/conv/miracl_conv_gui_options.py -t "Reg options" -v "Down-sampled auto-fluorescence (or Thy1) channel" \
    -f "Input clarity tiff folder (no default)" \
    "Output directory (def = working dir)" "Orient code (def = ASL)" "Labels Hemi [combined (def)/split]" \
    "Labels resolution [vox] (def = 10 'um')" "olfactory bulb incl. (def = 0)" "side (def = None)" \
    "extra int correct (def = 0)" -hf "$(usage)")

  # populate array
  arr=()
  while read -r line; do
    arr+=("$line")
  done <<<"$opts"

  inclar=$(echo "${arr[0]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Input file path: %s \n" "${inclar}"

  # check required input arguments

  if [[ -z ${inclar} ]] || [[ "${inclar}" == "No file was chosen" ]]; then
    usage
    echo "ERROR: <input clarity nii> was not chosen"
    exit 1
  fi

  if [[ -z ${orgclar} ]] || [[ "${orgclar}" == "No file was chosen" ]]; then
    usage
    echo "ERROR: <input clarity tiff folder> was not chosen"
    exit 1
  fi

  orgclar=$(echo "${arr[1]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Chosen clarity tiff directory: %s \n" "${orgclar}"

  work_dir=$(echo "${arr[2]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Chosen output directory: %s \n" "${work_dir}"

  ort=$(echo "${arr[3]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Chosen orient code: %s \n" "${ort}"

  hemi=$(echo "${arr[4]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Chosen labels hemi option: %s \n" "${hemi}"

  vox=$(echo "${arr[5]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Chosen vox (um): %s \n" "${vox}"

  bulb=$(echo "${arr[6]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Chosen olfactory bulb option: %s \n" "${bulb}"

  side=$(echo "${arr[7]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Chosen side option: %s \n" "${side}"

  prebias=$(echo "${arr[8]}" | cut -d ':' -f 2 | sed -e 's/^ "//' -e 's/"$//')

  printf "\n Chosen extra intensity correct: %s \n" "${prebias}"

fi

# make reg dir
if [[ -z ${work_dir} ]] || [[ "${work_dir}" == "None" ]]; then

  regdirfinal=${PWD}/reg_final
  regdir=${PWD}/clar_${atlas}_reg

else

  regdirfinal=${work_dir}/reg_final
  regdir=${work_dir}/clar_${atlas}_reg

fi

if [[ ! -d ${regdir} ]]; then

  printf "\n Creating registration folder\n"
  mkdir -p "${regdirfinal}" "${regdir}"

fi

# output log file of script

exec > >(tee -i "${regdir}"/clar_${atlas}_script.log)
exec 2>&1

#---------------------------

# set defaults and assert (check for input errors)

# orient code
if [[ -z ${ort} ]] || [[ "${ort}" == "None" ]]; then
  ort=ARS
fi
## if A-P flipped (PLS) & if R-L -> ALS

################################
# ATLAS SELECTION & VALIDATION
################################

# DEV NOTES
#
# ALLEN ATLAS
# +----------------+-----------+-------------------------------+-----------------------------------------------+
# | hemi           | side      | lbls                          | atlasref                                      |
# +----------------+-----------+-------------------------------+-----------------------------------------------+
# | combined       | any       | annotation_hemi_combined_XXum | average_template_XXum[_OBmasked].nii.gz       |
# | split          | lh        | annotation_hemi_split_XXum    | average_template_XXum_left[_OBmasked].nii.gz  |
# | split          | rh        | annotation_hemi_split_XXum    | average_template_XXum_right[_OBmasked].nii.gz |
# | split          | None      | annotation_hemi_split_XXum    | ERROR or default? (must pick lh/rh)           |
# +----------------+-----------+-------------------------------+-----------------------------------------------+
#
# WAXHOLM ATLAS
# +----------------+-----------+-----------------------------------------------+-------------------------------------------+
# | hemi           | side      | lbls                                          | atlasref                                  |
# +----------------+-----------+-----------------------------------------------+-------------------------------------------+
# | combined       | any       | WHS_SD_rat_atlas_v4.nii.gz                    | WHS_SD_rat_T2star_v1.01.nii.gz            |
# | split          | lh        | WHS_SD_rat_atlas_v4_left_hemi_IDS.nii.gz      | WHS_SD_rat_T2star_v1_01_left_hemi.nii.gz  |
# | split          | rh        | WHS_SD_rat_atlas_v4_right_hemi_IDS.nii.gz     | WHS_SD_rat_T2star_v1_01_right_hemi.nii.gz |
# | split          | None      | ERROR: must pick lh or rh                     | ERROR                                     |
# +----------------+-----------+-----------------------------------------------+-------------------------------------------+

################################
# DEFAULT ATLAS
################################
if [[ -z "${atlas}" || "${atlas}" == "None" ]]; then
  atlas="allen"
fi

################################
# ALLEN ATLAS
################################
if [ "${atlas}" == "allen" ]; then

  # If want to warp multi-res / hemi lbls
  if [[ -z ${lbls} ]] || [[ "${lbls}" == "None" ]]; then

    if [[ -z ${hemi} ]] || [[ "${hemi}" == "None" ]]; then

      hemi=combined

    else

      if [[ "${hemi}" != "combined" ]] && [[ "${hemi}" != "split" ]]; then

        printf "ERROR: < -m => (hemi) > only takes as inputs: combined or split"
        exit 1
      fi

    fi

    if [[ -z ${vox} ]] || [[ "${vox}" == "None" ]]; then

      vox=10

    else

      if [[ "${vox}" != 10 ]] && [[ "${vox}" != 25 ]] && [[ "${vox}" != 50 ]]; then

        printf "ERROR: < -v => (vox) > only takes as inputs: 10, 25 or 50"
        exit 1
      fi

    fi

    lbls=${atlasdir}/ara/annotation/annotation_hemi_${hemi}_${vox}um.nii.gz

  fi

################################
# WAXHOLM ATLAS
################################
elif [ "${atlas}" == "waxholm" ]; then
  if [[ -n "$vox" && "$vox" != "None" ]]; then
    echo "WARNING: -v (voxel size) is not allowed for Waxholm atlas -> will default to 39um."
  fi
  vox=39

  if [[ "$hemi" != "combined" && "$hemi" != "split" ]]; then
    echo "ERROR: -m (hemi) must be 'combined' or 'split' for Waxholm atlas."
    exit 1
  fi

  echo "atlas dir = ${atlasdir}"

  if [[ -z "${hemi}" || "${hemi}" == "None" || "${hemi}" == "combined" ]]; then
    hemi="combined"
    lbls=${atlasdir}/waxholm/annotation/WHS_SD_rat_atlas_v4.nii.gz
  elif [[ "$hemi" == "split" ]]; then
    if [[ "${side}" == "lh" ]]; then
      lbls=${atlasdir}/waxholm/split_hemis/WHS_SD_rat_atlas_v4/WHS_SD_rat_atlas_v4_left_hemi.nii.gz
    elif [[ "${side}" == "rh" ]]; then
      lbls=${atlasdir}/waxholm/split_hemis/WHS_SD_rat_atlas_v4/WHS_SD_rat_atlas_v4_right_hemi.nii.gz
    else
      printf "${side}\n"
      printf "ERROR: < -s => (side) > only takes as inputs: rh or lh\n"
      exit 1
    fi
  else
    printf "ERROR: < -a => (atlas) > Only accepted atlases (inputs) are: 'allen' or 'waxholm'"
    exit 1
  fi

fi

# set side for hemisphere registration
if [[ -z ${side} ]] || [[ "${side}" == "None" ]]; then
  side=""
elif [[ "${side}" == "rh" ]]; then
  side="_right"
elif [[ "${side}" == "lh" ]]; then
  side="_left"
else
  printf "ERROR: < -s => (side) > only takes as inputs: rh or lh"
  exit 1
fi

base=$(basename "${lbls}")
lblsname=${base%%.*}

# olfactory bulb
if [[ -z ${bulb} ]] || [[ "${bulb}" == "None" ]] || [[ "${bulb}" == "0" ]]; then
  bulb=0
  custom_lbls=${regdir}/${lblsname}.nii.gz

  if [[ "${atlas}" == "waxholm" ]]; then
    # Waxholm split-hemi labels ship as separate L/R files with plain IDs,
    # so no second hemi==split pass is needed.
    printf "\n Waxholm olfactory bulb removal\n"
    printf "   input  (lbls):        %s\n" "${lbls}"
    printf "   output (custom_lbls): %s\n" "${custom_lbls}"
    # NOTE: Removed the following regions:
    # - 64: Glomerular layer of the accessory olfactory bulb
    # - 65: Glomerular layer of the olfactory bulb
    # - 66: Olfactory bulb, unspecified
    # - 180: lateral olfactory tract
    # - 73: anterior commissure, intrabulbar part
    # - 502: Nucleus of the lateral olfactory tract
    c3d "${lbls}" -replace 64 0 65 0 66 0 180 0 73 0 502 0 -type ushort -o "${custom_lbls}"
  else
    # Allen atlas
    printf "\n Removing olfactory bulb from %s\n" "${custom_lbls}"
    c3d "${lbls}" -replace 507 0 196 0 206 0 1016 0 204 0 900 0 665 0 698 0 -o "${custom_lbls}"

    if [[ "${hemi}" == "split" ]]; then
        c3d "${custom_lbls}" -replace 20507 0 20196 0 20206 0 3016 0 20204 0 20900 0 20665 0 20698 0 -o "${custom_lbls}"
    fi
  fi

  lbls=${custom_lbls}

else

  if [[ "${bulb}" != 0 ]] && [[ "${bulb}" != 1 ]]; then

    printf "ERROR: < -b = > (bulb) > only takes as inputs: 0 or 1"
    exit 1

  fi

fi

# pre-bias
if [[ -z ${prebias} ]] || [[ "${prebias}" == "None" ]]; then
  prebias=0
fi

# save mosaic
if [[ -z ${savefig} ]] || [[ "${savefig}" == "None" ]]; then
  savefig=1
fi

# warp high-res clar
if [[ -z ${warphres} ]] || [[ "${warphres}" == "None" ]]; then
  warphres=0
fi

# save tiff versions of the registered labels
if [[ -z ${savetiff} ]] || [[ "${savetiff}" == "None" ]]; then
  savetiff=1
fi
if [[ "${savetiff}" != 0 ]] && [[ "${savetiff}" != 1 ]]; then
  printf "ERROR: < -T => (save label tiffs) > only takes as inputs: 0 or 1\n"
  exit 1
fi

# Check and validate percentile_thr input
if [[ -z "${percentile_thr}" ]] || [[ "${percentile_thr}" == "None" ]]; then
  percentile_thr=5
fi
if ! [[ "$percentile_thr" =~ ^[0-9]*\.?[0-9]+$ ]]; then
  echo "ERROR: Percentile threshold must be an int or float."
  exit 1
fi
if (($(echo "$percentile_thr < 0" | bc -l))) || (($(echo "$percentile_thr > 100" | bc -l))); then
  echo "ERROR: Percentile threshold must be between 0 and 100."
  exit 1
fi

if [[ "$atlas" == "allen" ]]; then
  # If user supplied Python Otsu flags -> reject
  if [[ -n "$otsu_inside" || -n "$otsu_outside" || -n "$otsu_bins" ]]; then
    echo ""
    echo "WARNING: Otsu flags (-I, -O, -B) for SimpleITK method are ignored for Allen atlas."
    unset otsu_inside otsu_outside otsu_bins
    echo "Atlas = Allen -> Using ANTs Otsu pipeline instead"
  fi
fi

# Print final args to screen for user
printf "\n######################################################\n\n"
printf "The following arguments will be used for registration:\n\n"
printf "i: Down-sampled nii file: %s\n" "${inclar}"
printf "c: Clarity tiff folder: %s\n" "${orgclar}"
printf "r: Output directory: %s\n" "${work_dir}"
printf "o: Orientation code: %s\n" "${ort}"
printf "a: Atlas: %s\n" "${atlas}"
printf "m: Hemisphere: %s\n" "${hemi}"
printf "P: Percentile threshold: %s\n" "${percentile_thr}"
if [[ "$atlas" == "allen" ]]; then
  printf "v: Labels voxel size: %s\n" "${vox}"
  printf "b: Olfactory bulb included: %s\n" "${bulb}"
fi
printf "s: Side: %s\n" "${side}"
printf "t: Custom atlas: %s\n" "${cust_atlas}"
printf "l: Atlas labels to warp: %s\n" "${lbls}"
printf "p: Prebias: %s\n" "${prebias}"
printf "f: Save Mosaic figure: %s\n" "${savefig}"
printf "w: Warp high-res clarity to atlas space: %s\n" "${warphres}"
printf "T: Save label tiffs: %s\n" "${savetiff}"
printf "n: Channel #: %s\n" "${cn}"
printf "x: Channel prefix: %s\n" "${cp}"
if [[ "$atlas" == "waxholm" ]]; then
  printf "I: Otsu inside: %s\n" "${otsu_inside:-1}"
  printf "O: Otsu outside: %s\n" "${otsu_outside:-0}"
  printf "B: Otsu bins: %s\n" "${otsu_bins:-200}"
  if [[ "${close_radius}" == "-99999" ]]; then
    printf "R: Otsu mask closing radius: 25 (default)\n"
  else
    printf "R: Otsu mask closing radius: %s\n" "${close_radius}"
  fi
fi
printf "\n######################################################\n"

# get time

START=$(date +%s)

#---------------------------
#---------------------------

# 1) Process clarity Functions

# Function to check if file exists then runs other command

function ifdsntexistrun() {

  local outfile="$1"
  local outstr="$2"
  local fun="${@:3}"

  if [[ ! -f ${outfile} ]]; then

    printf "\n %s \n" "${outstr}"
    echo "$fun"
    eval "${fun}"

  else

    printf "\n %s already exists ... skipping \n" "${outfile}"

  fi

}

# resample to 0.05mm voxel size

function resampleclar() {

  local inclar=$1
  local vox=$2
  local ifspacing=$3
  local interp=$4
  local resclar=$5

  ifdsntexistrun "${resclar}" "Resampling CLARITY input" \
    ResampleImage 3 "${inclar}" "${resclar}" "${vox}"x"${vox}"x"${vox}" "${ifspacing}" "${interp}"

  # c3d ${resclar} -type ushort -o ${resclar}

}

# get brain mask (thresh & conn comp)
## ISSUE
function getbrainmask() {
  local resclar=$1
  local sharp=$2
  local median=$3
  local brain=$4
  local mask=$5
  local biasin=$6
  local otsumaskthr=$7
  local otsumask=$8
  local otsucp=$9
  local otsu=${10}

  # sharpen
  ifdsntexistrun "${sharp}" "Sharpening image" ImageMath 3 "${sharp}" Sharpen "${resclar}"

  # smooth
  ifdsntexistrun "${median}" "Median Filtering" SmoothImage 3 "${sharp}" 2 "${median}" 1 1

  # bias correct in
  ifdsntexistrun "${biasin}" "Bias correcting input" N3BiasFieldCorrection 3 "${median}" "${biasin}" 2
  #    ifdsntexistrun ${biasin} "Bias correcting input" N4BiasFieldCorrection -i ${median} -o ${biasin} -s 2

  if [[ "$atlas" == "allen" ]]; then
    # Otsu threshold
    ifdsntexistrun "${otsumaskthr}" "Otsu thresholding" ThresholdImage 3 "${biasin}" "${otsumaskthr}" Otsu 6

    # # create mask
    # #    ifdsntexistrun ${otsumask} "Thresholding mask" ThresholdImage 3 ${otsumaskthr} ${otsumask} 3 6
    # # ifdsntexistrun ${otsumask} "Thresholding mask" ThresholdImage 3 ${otsumaskthr} ${otsumask} 2 6
    ifdsntexistrun "${otsumask}" "Thresholding mask" ThresholdImage 3 "${otsumaskthr}" "${otsumask}" 1 6

    # # get masked
    # ifdsntexistrun ${otsucp} "Create masked image" MultiplyImages 3 ${biasin} ${otsumask} ${otsucp} 1
    ifdsntexistrun "${otsu}" "Create masked image" MultiplyImages 3 "${biasin}" "${otsumask}" "${otsu}" 1

  elif [[ "$atlas" == "waxholm" ]]; then
    local close_radius_arg=""
    if [[ "${close_radius}" != "-99999" ]]; then
      close_radius_arg="--close-radius ${close_radius}"
    fi

    ifdsntexistrun "${otsumask}" "Binary Otsu mask (Python)" python3 "${MIRACL_HOME}/reg/miracl_reg_clar-otsu_utility.py" \
      --input "${biasin}" \
      --mask "${otsumask}" \
      --masked "${otsu}" \
      --inside "${otsu_inside:-1}" \
      --outside "${otsu_outside:-0}" \
      --bins "${otsu_bins:-200}" \
      ${close_radius_arg}
  fi

}

# N4 bias correct

function biasfieldcorr() {

  local resclar=$1
  local biasclar=$2
  local mask=$3

  # make sure same clar & mask occupy same space
  c3d "${resclar}" "${mask}" -copy-transform -o "${mask}"

  ifdsntexistrun "${biasclar}" "Bias-correcting CLARITY image with N4" \
    N4BiasFieldCorrection -d 3 -i "${resclar}" -s 2 -t [0.15,0.01,200] -x "${mask}" -o "${biasclar}"

}

# Extra field correct

function extrabiasfieldcorr() {

  local biasclar=$1
  local mask=$2

  printf"\n Performing extra bias correction step\n"
  c3d "${biasclar}" -as B -thresh 65% 75% 1 0 "${mask}" -times -push B -times -scale 5 -push B -add -o "${biasclar}"

}

# Pad image

function padimage() {

  local biasclar=$1
  local padclar=$2

  if [[ "${atlas}" == "allen" ]]; then
    ifdsntexistrun "${padclar}" "Padding image with 15% of voxels" c3d "${biasclar}" -pad 15% 15% 0 -o "${padclar}"
  elif [[ "${atlas}" == "waxholm" ]]; then
    ifdsntexistrun "${padclar}" "Padding image with 30% of voxels" c3d "${biasclar}" -pad 30% 30% 0 -o "${padclar}"
  fi

}

# Remove outline w erosion & dilation

# Thr

function thresh() {

  local biasclar=$1
  local p1=$2
  local p2=$3
  local t1=$4
  local t2=$5
  local thrclar=$6

  ifdsntexistrun "${thrclar}" "Thresholding CLARITY image" \
    c3d "${biasclar}" -threshold ${p1}% ${p2}% "${t1}" "${t2}" -o "${thrclar}"

}

# Ero

function erode() {

  local thrclar=$1
  local erorad=$2
  local eromask=$3

  ifdsntexistrun "${eromask}" "Eroding CLARITY mask" ImageMath 3 "${eromask}" ME "${thrclar}" "${erorad}"

}

# Dil

function dilate() {

  local eromask=$1
  local dilrad=$2
  local dilmask=$3

  ifdsntexistrun "${dilmask}" "Dilating CLARITY mask" ImageMath 3 "${dilmask}" MD "${eromask}" "${dilrad}"

}

# mask

function maskimage() {

  local biasclar=$1
  local dilmask=$2
  local betclar=$3

  ifdsntexistrun "${betclar}" "Removing CLARITY image outline artifacts" \
    MultiplyImages 3 "${biasclar}" "${dilmask}" "${betclar}"

}

# Orient

function orientimg() {

  local betclar=$1
  local orttag=$2
  local ortint=$3
  local orttype=$4
  local ortclar=$5

  ifdsntexistrun "${ortclar}" "Orienting CLARITY to standard orientation" \
    c3d "${betclar}" -orient "${orttag}" -interpolation "${ortint}" -type "${orttype}" -o "${ortclar}"

}

# Smooth image

function smoothimg() {

  local ortclar=$1
  local sigma=$2
  local smclar=$3

  #	ifdsntexistrun ${smclar} "Smoothing CLARITY image" SmoothImage 3 ${ortclar} ${sigma} ${smclar} 1 1
  ifdsntexistrun "${smclar}" "Smoothing CLARITY image" c3d "${ortclar}" -smooth "${sigma}vox" -o "${smclar}"

}

# Crop to smallest roi

function croptosmall() {

  local smclar=$1
  local trim=$2
  local clarroi=$3

  ifdsntexistrun "${clarroi}" "Cropping CLARITY image to smallest ROI" \
    c3d "${smclar}" -trim "${trim}"vox -o "${clarroi}"
  # c3d ${smclar} -trim ${trim}vox -type ushort -o ${clarroi}

}

#---------------------------

# 2a) initialize registration Function

function initclaratlasreg() {

  # Init imgs
  clarroi=$1
  atlasref=$2

  # Init tform
  initform=$3

  # Init parms
  deg=$4
  radfrac=$5
  useprincax=$6
  localiter=$7

  # Out imgs
  initatlas=$8

  # Init reg
  ifdsntexistrun "${initform}" "Initializing registration ..." \
    antsAffineInitializer 3 "${clarroi}" "${atlasref}" "${initform}" "${deg}" "${radfrac}" "${useprincax}" "${localiter}" 2>/dev/null &

  # kill after 3 min (gcc issue)
  if [[ ! -f "${initatlas}" ]]; then
    sleep 180

    kill -9 $(ps -e | grep antsAffineInit | awk '{print $1}')
  fi

  # Warp atlas
  ifdsntexistrun "${initatlas}" "initializing atlas template" \
    antsApplyTransforms -i "${atlasref}" -r "${clarroi}" -t "${initform}" -o "${initatlas}"

}

#---------------------------

# 2b) Register to ${atlas} atlas Function

function regclaratlas() {

  # Reg inputs
  local clarroi=$1
  local initatlas=$2

  # Reg parms
  local trans=$3
  local spldist=$4
  local rad=$5
  local prec=$6
  local thrds=$7

  # Reg out
  local antsatlas=$8

  # convert init atlas into int
  c3d "${initatlas}" -type int -o "${initatlas}"

  # Perform ANTs registration between CLARITY and atlas

  ifdsntexistrun "${antsatlas}" "Registering CLARITY data to ${atlas} atlas ... this will take a while" \
    ants_miracl_clar -d 3 -f "${clarroi}" -m "${initatlas}" -o "${regdir}/${atlas}_clar_ants" -t "${trans}" -p "${prec}" \
    -n "${thrds}" -s "${spldist}" -r "${rad}" | tee "${regdir}"/ants_reg.log

}

#---------------------------

# 3) Warp atlas labels to original CLARITY Function

function warpatlaslbls() {

  # In imgs
  local smclar=$1
  local lbls=$2

  # In tforms
  local antswarp=$3
  local antsaff=$4
  local initform=$5

  # Out lbls
  local wrplbls=$6

  # Ort pars
  local ortlbls=$7

  # swap lbls
  local swplbls=$8
  local tiflbls=$9

  # Up lbls
  local inclar=${10}
  local reslbls=${11}
  local restif=${12}

  # Vox
  local vox=${13}

  # Res clar
  local smclarres=${14}

  # lbls to org nii
  local inclar=${15}
  local orgortlbls=${16}
  local lblsorgnii=${17}

  local wrplblsorg=${18}
  local unpadtif=${19}

  # lbls to high res tiff
  local orgclar=${20}
  local tiflblszstack=${21}
  local tifdirreg=${22}
  local tifdirregfinal=${23}

  # orgclar, tiflbls_zstack , tifdir_reg, tifdir_regfinal

  # Upsample ref
  vres=$(python -c "print (${vox}/1000.0)")

  # res clar in
  ifdsntexistrun "${smclarres}" "Upsampling reference image" \
    ResampleImage 3 "${smclar}" "${smclarres}" "${vres}"x"${vres}"x"${vres}" 0 3

  # convert to ushort!
  # ConvertImagePixelType ${smclarres} ${smclarres} 3
  # c3d ${smclarres} -type ushort -o ${smclarres}

  # warp to registered clarity
  ifdsntexistrun "${wrplbls}" "Applying ants deformation to ${atlas} labels" \
    antsApplyTransforms -d 3 -r "${smclarres}" -i "${lbls}" -n MultiLabel -t "${antswarp}" "${antsaff}" "${initform}" \
    -o "${wrplbls}" --float

  # get org tag
  ortmatrix=$(PrintHeader "${inclar}" 4 | tr 'x' ' ')

  # get img dim (also used by the nifti label extraction further down, so it is
  # computed here, outside the optional tiff block)
  alldim=$(PrintHeader "${inclar}" 2)
  IFS='x' read -ra dimensions <<<"$alldim"
  x="${dimensions[0]}"
  y="${dimensions[1]}"
  z="${dimensions[2]}"
  yz="${dimensions[1]}x${dimensions[2]}"
  printf "\n alldim: %s\n" "${alldim}"
  printf "  x: %s\n" "${x}"
  printf "  y: %s\n" "${y}"
  printf "  z: %s\n" "${z}"
  printf "  yz: %s\n" "${yz}"

  # Tiff versions of the labels (-T, default 1). None of these outputs are used by
  # the nifti steps after this block, so skipping them leaves the niftis unchanged.
  if [[ "${savetiff}" == 1 ]]; then

    ifdsntexistrun "${ortlbls}" "Orienting ${atlas} labels" SetDirectionByMatrix "${wrplbls}" "${ortlbls}" "${ortmatrix}"

    # swap dim (x=>y / y=>x)
    # ifdsntexistrun ${swplbls} "Swapping label dimensions" \
    # PermuteFlipImageOrientationAxes 3 ${ortlbls} ${swplbls}  1 0 2  0 0 0

    ifdsntexistrun "${unpadtif}" "Swapping label dimensions & converting to tif" \
      PermuteFlipImageOrientationAxes 3 "${ortlbls}" "${unpadtif}" 1 0 2 0 0 0

    # ifdsntexistrun ${tiflbls} "Un-padding high res tif" c3d ${unpadtif} -pad -15% -15% -o ${tiflbls}

    if [[ "${vox}" == 10 ]]; then
      padvox=11.5
    else
      padvox=12
    fi

    printf "\n pad vox: %s\n" "${padvox}"

    ifdsntexistrun "${tiflbls}" "Un-padding high res tif" c3d "${unpadtif}" -pad -"${padvox}"% -"${padvox}"% -o "${tiflbls}"

    # create hres tif lbls

    # upsample to img dimensions
    # df=`echo ${inclar} | egrep -o "[0-9]{2}x_down" | egrep -o "[0-9]{2}"`

    # Print calculated downsampling factor
    # printf "\nUsing downsampling factor $df.\n"

    # # Print header dimensions
    # printf "\nHeader dimensions:\nx = $x\ny = $y\nyz = $yz\nz = $z\n"

    # ox=$(($y*$df)) ;
    # oy=$(($x*$df)) ;
    # oz=$(($z*$df)) ;

    # # Print upsamle dimensions
    # printf "\nUpsample dimensions:\nox = $ox\noy = $oy\noz = $oz\n"

    # ifdsntexistrun ${restif} "Converting high res lbls to tif" \
    # c3d ${tiflbls} -resample ${ox}x${oy}x${oz}mm -o ${restif}

    # get tiflbls dim
    # tiflblsdim=$(PrintHeader reg_final/annotation_hemi_combined_"${vox}"um_clar_vox.tif 2)
    printf "tiflbls: %s\n" "${tiflbls}"
    tiflblsdim=$(PrintHeader "${tiflbls}" 2)
    IFS='x' read -ra dimensions <<<"$tiflblsdim"
    tiflblsx="${dimensions[0]}"
    tiflblsy="${dimensions[1]}"
    tiflblsz="${dimensions[2]}"
    tiflblsyz="${dimensions[1]}x${dimensions[2]}"
    printf "  tiflblsdim: %s\n" "${tiflblsdim}"
    printf "  tiflblsx: %s\n" "${tiflblsx}"
    printf "  tiflblsy: %s\n" "${tiflblsy}"
    printf "  tiflblsz: %s\n" "${tiflblsz}"
    printf "  tiflblsyz: %s\n" "${tiflblsyz}"

    # get num slices (z dim)
    orgclar=$(realpath "${orgclar}")

    if [[ "${channum}" == "-999999" && "${chanprefix}" == "-999999" ]]; then
      orgclarz=$(ls "${orgclar}"/*.tif* | wc -l)
      firstslice="${orgclar}/$(ls "${orgclar}" | head -n1)"
    else
      find_channel_files() {
        local channel_pattern="${chanprefix}${channum}"
        find "${orgclar}" -maxdepth 1 -name "*${channel_pattern}*" "$@"
      }

      orgclarz=$(find_channel_files | wc -l)
      firstslice=$(find_channel_files -print | head -n 1)
    fi

    # get first_slice dim
    firstslicedim=$(PrintHeader "${firstslice}" 2)
    IFS='x' read -ra dimensions <<<"${firstslicedim}"
    firstslicex="${dimensions[0]}"
    firstslicey="${dimensions[1]}"
    printf "  orgclarz: %s\n" "${orgclarz}"
    printf "  firstslice: %s\n" "${firstslice}"
    printf "  firstslicedim: %s\n" "${firstslicedim}"
    printf "  firstslicex: %s\n" "${firstslicex}"
    printf "  firstslicey: %s\n" "${firstslicey}"

    printf "\n orgclar: %s \n" "${orgclar}"
    printf "\n orgclar z: %s \n" "${orgclarz}"

    ifdsntexistrun "${tiflblszstack}" "Resampling high res tif" ResampleImage 3 "${tiflbls}" "${tiflblszstack}" "${tiflblsx}"x"${tiflblsy}"x"${orgclarz}" 1 1 3
    # 1- Spacing , 1- NN, 3- ushort

    if [[ ! -d "${tifdirreg}" ]]; then
      mkdir -p "${tifdirreg}" "${tifdirregfinal}"
    fi

    firstlbl="${tifdirreg}"/lbls_slice_000000.tif

    # Create a series of 2D TIFF files, one for each slice in the original 3D stack
    python /code/miracl/reg/miracl_reg_clar-atlas_utility.py "${tiflblszstack}" "${tifdirreg}" "lbls_slice_%06d.tif"

    # Start loop from zero index
    loop_z=$(python -c "print(${orgclarz}-1)")

    firstlblclar=${tifdirregfinal}/lbls_clar_slice_000000.tif

    printf "\n firstslice: %s \n" "${firstslice}"
    printf "\n firstslice x: %s \n" "${firstslicex}"
    printf "\n firstslice y: %s \n" "${firstslicey}"

    # printf "\n loop z: ${loop_z} \n"

    if [[ ! -f "${firstlblclar}" ]]; then

      printf "\n Resampling tiff slices to original space \n"

      for i in $(seq 0 "${loop_z}"); do
        i=$(printf %06d "$i")
        ResampleImage 2 "${tifdirreg}"/lbls_slice_"${i}".tif "${tifdirregfinal}"/lbls_clar_slice_"${i}".tif "${firstslicex}"x"${firstslicey}" 1 1 3
      done

    fi

  else 
    printf "\n Skipping tiff versions of the labels (-T 0) \n"
  fi

  # warp nifti to org space
  orgspacing=$(PrintHeader "${inclar}" 1)

  ifdsntexistrun "${wrplblsorg}" "Resampling labels to original space" \
    ResampleImage 3 "${wrplbls}" "${wrplblsorg}" "${orgspacing}" 0 1

  ifdsntexistrun "${orgortlbls}" "Orienting ${atlas} labels to original space" \
    SetDirectionByMatrix "${wrplblsorg}" "${orgortlbls}" "${ortmatrix}"

  # extract region, place it in inclar's coordinate space, and cast to
  # uint32 - all done in python/nibabel, not c3d. orgortlbls is ~7.5B
  # elements, and c3d has been confirmed to silently corrupt output on data
  # this large in *two* separate ways: `-region` returns all-zero past 2^31
  # elements, and `-copy-transform ... -o`'s write path truncated ~55% of
  # the z-extent even without erroring or producing a wrong bounding box.
  ifdsntexistrun ${lblsorgnii} "Extracting labels to original size" \
    python3 "${MIRACL_HOME}/reg/miracl_reg_extract_region_utility.py" \
    "${orgortlbls}" "${x}" "${y}" "${z}" "${inclar}" "${lblsorgnii}"

  # # extract region
  # lblsdim=$(PrintHeader "${orgortlbls}" 2)
  # lx=${lblsdim%%x*}
  # lyz=${lblsdim#*x}
  # ly=${lyz%x*}
  # lz=${lblsdim##*x}

  # xd=$(($lx - $x))
  # yd=$(($ly - $y))
  # zd=$(($lz - $z))

  # xr=$(($xd / 2))
  # yr=$(($yd / 2))
  # zr=$(($zd / 2))

  # ifdsntexistrun ${lblsorgnii} "Extracting labels to original size" \
  #   c3d ${orgortlbls} -region ${xr}x${yr}x${zr} ${alldim} -o ${lblsorgnii}

  # c3d ${inclar} ${lblsorgnii} -copy-transform -o ${lblsorgnii}

  # # set type to int16, to match original labelmap
  # c3d ${lblsorgnii} -type uint -o ${lblsorgnii}
}

#---------------------------

# 4a) Warp input CLARITY to atlas Function

function warpinclaratlas() {

  # Ort clar
  inclar=$1
  ortclartag=$2
  ortclarint=$3
  ortclartype=$4
  orthresclar=$5

  # Reg to atlas
  atlashres=$6
  initform=$7
  antsaff=$8
  antsinvwarp=$9

  regorgclar=${10}

  # Orient channel to std
  orientimg "${inclar}" "${ortclartag}" "${ortclarint}" "${ortclartype}" "${orthresclar}"

  # Apply warps
  ifdsntexistrun "${regorgclar}" "Applying ants deformation to input CLARITY" \
    antsApplyTransforms -r "${atlashres}" -i "${orthresclar}" -n Bspline \
    -t [ "${initform}," 1 ] [ "${antsaff}," 1 ] "${antsinvwarp}" -o "${regorgclar}" --float

}

#---------------------------

# 4b) Warp down 3x CLARITY (high res) to atlas Function

function warphresclaratlas() {

  # Ort clar
  hresclar=$1
  ortclartag=$2
  ortclarint=$3
  ortclartype=$4
  orthresclar=$5

  # Reg to atlas
  atlashres=$6
  initform=$7
  antsaff=$8
  antsinvwarp=$9

  regorgclar=${10}

  # Orient channel to std
  orientimg "${hresclar}" "${ortclartag}" "${ortclarint}" "${ortclartype}" "${orthresclar}"

  # Apply warps
  ifdsntexistrun "${regorgclar}" "Applying ants deformation to high-res CLARITY" \
    antsApplyTransforms -r "${atlashres}" -i "${orthresclar}" -n Bspline \
    -t [ "${initform}", 1 ] [ "${antsaff}," 1 ] "${antsinvwarp}" -o "${regorgclar}" --float

}

#---------------------------

# 5) Create Tiled Mosaic

function createtiledimg() {
  local smclarres=$1
  local clipped=$2
  local wrplbls=$3
  local rgb_lbls=$4
  local lbl_mask=$5
  local custom_lut=$6
  local mosaic=$7
  local reghemi=$8

  # clip clar intensities
  ifdsntexistrun "${clipped}" "Clipping CLARITY intensities" \
    # c3d "${smclarres}" -stretch 2% 98% 0 255 -clip 0 255 -o "${clipped}"
    c3d "${smclarres}" -stretch 2% 98% 0 255 -clip 0 255 -type uchar -o "${clipped}"

  ifdsntexistrun "${lbl_mask}" "Making labels mask" \
    ThresholdImage 3 "${wrplbls}" "${lbl_mask}" 1 inf 1 0

  # create rgb labels
  ifdsntexistrun "${rgb_lbls}" "Creating RGB labels" \
    ConvertScalarImageToRGB 3 "${wrplbls}" "${rgb_lbls}" "${lbl_mask}" custom "${custom_lut}"

  # create image
  if [[ "${reghemi}" == "combined" ]]; then
    png_dir=2
    flip='0x1'
  else
    png_dir=0
    flip='0x0'
  fi

  ifdsntexistrun "${mosaic}" "Creating tiled mosaic image"
  #    CreateTiledMosaic -i ${clipped} -r ${rgb_lbls} -a 0.3 -o ${mosaic} -t -1x7 -f '0x1' -s [10,350,1000] -x ${lbl_mask}
  CreateTiledMosaic -i "${clipped}" -r "${rgb_lbls}" -a 0.3 -o "${mosaic}" -f "${flip}" -x "${lbl_mask}" -d "${png_dir}"

}

#---------------------------
#---------------------------

# Build main function

function main() {
  echo "This is the checked version of registration!"

  # 1) Process clarity

  # Apply percentile threshold if provided as arg > 0
  if (($(echo "$percentile_thr > 0" | bc -l))); then
    python3 /code/miracl/reg/miracl_reg_clar-per_thr_utillity.py "$inclar" "$percentile_thr" "$regdir"

    thr_file="${regdir}/$(basename "$inclar")"

    # Point inclar to the new thresholded file
    inclar="$thr_file"
  fi

  # resample to 0.05mm voxel
  resclar="${regdir}"/clar_res0.05.nii.gz
  resampleclar "${inclar}" 0.05 0 4 "${resclar}"

  # get brain mask (thresh & largest comp)
  mask=${regdir}/brain_mask.nii.gz
  brain=${regdir}/brain.nii.gz
  sharp=${regdir}/clar_res0.05_sharp.nii.gz
  median=${regdir}/clar_res0.05_median.nii.gz
  biasin=${regdir}/clar_res0.05_median_bias.nii.gz
  otsumaskthr=${regdir}/clar_res0.05_median_bias_otsu_mask_prethr.nii.gz
  otsumask=${regdir}/clar_res0.05_median_bias_otsu_mask.nii.gz
  otsucp=${regdir}/clar_res0.05_median_bias_otsu_precp.nii.gz
  otsu=${regdir}/clar_res0.05_median_bias_otsu.nii.gz

  if [[ ! -f "${otsu}" ]]; then
    getbrainmask "${resclar}" "${sharp}" "${median}" "${brain}" "${mask}" "${biasin}" "${otsumaskthr}" "${otsumask}" "${otsucp}" "${otsu}"
  fi

  # Mask
  masclar=${regdir}/clar_res0.05_masked.nii.gz
  maskimage "${resclar}" "${otsumask}" "${masclar}"
  # maskimage "${resclar}" "${betmask}" "${masclar}"

  if [[ "${prebias}" == 1 ]]; then
    biasclar=${masclar}
  else
    # N4 bias correct
    biasclar=${regdir}/clar_res0.05_bias.nii.gz
    biasfieldcorr "${masclar}" "${biasclar}" "${otsumask}"

  fi

  # pad image
  padclar=${regdir}/clar_res0.05_pad.nii.gz
  padimage "${biasclar}" "${padclar}"

  # Orient
  ortclar=${regdir}/clar_res0.05_ort.nii.gz
  orientimg "${padclar}" "${ort}" Cubic float "${ortclar}"

  # Smooth, convert datatype to ushort
  smclar=${regdir}/clar_res0.05_sm.nii.gz
  smoothimg "${ortclar}" 0.25 "${smclar}"
  # c3d ${smclar} -type ushort -o ${smclar}

  # make clarity copy, convert datatype to ushort
  clarlnk=${regdir}/clar.nii.gz
  if [[ ! -f "${clarlnk}" ]]; then cp "${smclar}" "${clarlnk}"; fi

  #---------------------------

  # 2a) initialize registration

  # Atlas template
  if [[ -z "${cust_atlas}" ]] || [[ "${cust_atlas}" == "None" ]]; then
    if [ "${atlas}" == "allen" ]; then
      if [[ "${bulb}" == 0 ]]; then
        atlasref=${atlasdir}/ara/template/average_template_25um_OBmasked${side}.nii.gz

      elif [[ "${bulb}" == 1 ]]; then
        atlasref=${atlasdir}/ara/template/average_template_25um${side}.nii.gz
      fi
    elif [[ "${atlas}" == "waxholm" ]]; then
      if [[ -z "${side}" || "${side}" == "None" ]]; then
        atlasref=${atlasdir}/waxholm/template/WHS_SD_rat_T2star_v1.01.nii.gz
      elif [[ "${side}" == "_left" ]]; then
        atlasref=${atlasdir}/waxholm/split_hemis/WHS_SD_rat_T2star_v1_01/WHS_SD_rat_T2star_v1_01_left_hemi.nii.gz
      elif [[ "${side}" == "_right" ]]; then
        atlasref=${atlasdir}/waxholm/split_hemis/WHS_SD_rat_T2star_v1_01/WHS_SD_rat_T2star_v1_01_right_hemi.nii.gz
      else
        printf "side: %s\n" "${side}"
        printf "ERROR: < -s => (side) > only takes as inputs: rh or lh\n"
        exit 1
      fi
    fi
  else
    # custom input Allen atlas
    atlasref=${cust_atlas}

    custom_lbls=${regdir}/${lblsname}.nii.gz
    c3d "${atlasref}" "${lbls}" -reslice-identity -o "${custom_lbls}"
    lbls=${custom_lbls}
  fi

  printf "Altas template used: %s" "${atlasref}"

  initform=${regdir}/init_tform.mat

  # Init parms

  deg=1         # search increment in degrees
  radfrac=1     # arc around principal axis
  useprincax=0  # rotation searched around principal axis
  localiter=500 # num of iteration for optimization at search point

  # Out atlas
  initatlas=${regdir}/init_"${atlas}".nii.gz

  initclaratlasreg "${clarlnk}" "${atlasref}" "${initform}" "${deg}" "${radfrac}" "${useprincax}" "${localiter}" "${initatlas}"

  #---------------------------

  # 2b) Register to atlas

  # Parameters:

  # transform
  trans=b #Bspline Syn
  # spline distance 26
  spldist=26
  # cross correlation radius
  rad=2
  # precision
  prec=d # double precision (otherwise ITK error in some cases!)
  # get num of threads
  thrds=$(nproc)

  # Out atlas
  antsatlas=${regdir}/"${atlas}"_clar_antsWarped.nii.gz

  regclaratlas "${clarroi}" "${initatlas}" "${trans}" "${spldist}" "${rad}" "${prec}" "${thrds}" "${antsatlas}"

  #---------------------------

  # 3) Warp atlas labels to original CLARITY (down sampled 2x)

  # Tforms
  antswarp=${regdir}/"${atlas}"_clar_ants1Warp.nii.gz
  antsaff=${regdir}/"${atlas}"_clar_ants0GenericAffine.mat

  # Out lbls
  wrplbls=${regdirfinal}/${lblsname}_clar_downsample.nii.gz
  ortlbls=${regdir}/${lblsname}_ants_ort.nii.gz
  swplbls=${regdir}/${lblsname}_ants_swp.nii.gz
  tiflbls=${regdirfinal}/${lblsname}_clar_vox.tif
  reslbls=${regdirfinal}/${lblsname}_clar.nii.gz
  unpadtif=${regdir}/${lblsname}_unpad_clar.tif
  restif=${regdirfinal}/${lblsname}_clar.tif

  smclarres=${regdirfinal}/clar_downsample_res${vox}um.nii.gz

  wrplblsorg=${regdir}/${lblsname}_ants_org.nii.gz
  orgortlbls=${regdir}/${lblsname}_ants_org_ort.nii.gz
  lblsorgnii=${regdirfinal}/${lblsname}_clar_space_downsample.nii.gz

  tiflblszstack=${regdir}/${lblsname}_unpad_clar_zstack.tif
  tifdirreg=${regdir}/${lblsname}_tiff
  tifdirregfinal=${regdirfinal}/${lblsname}_tiff_clar

  # orgclar, tiflbls_zstack , tifdir_reg, tifdir_regfinal

  warpatlaslbls "${smclar}" "${lbls}" "${antswarp}" "${antsaff}" "${initform}" "${wrplbls}" \
    "${ortlbls}" "${swplbls}" "${tiflbls}" "${inclar}" "${reslbls}" "${restif}" "${vox}" \
    "${smclarres}" "${inclar}" "${orgortlbls}" "${lblsorgnii}" "${wrplblsorg}" "${unpadtif}" \
    "${orgclar}" "${tiflblszstack}" "${tifdirreg}" "${tifdirregfinal}"

  #---------------------------

  # Save registered labels to exportpath
  if [[ -n "${exportpath}" ]]; then
    if [[ -f "${lblsorgnii}" ]]; then
      mkdir -p "$(dirname "${exportpath}")"
      cp "${lblsorgnii}" "${exportpath}"
      echo "Exported ${lblsorgnii} -> ${exportpath}"
    else
      echo "WARN: ${lblsorgnii} was not created" >&2
    fi
  fi

  # 4) Warp input CLARITY to atlas

  # ort hres clar
  ortinclar="${regdir}"/clar_ort.nii.gz

  # hres atlas
  atlashres="${atlasdir}"/ara/template/average_template_10um.nii.gz

  # ants inv warp
  antsinvwarp="${regdir}"/${atlas}_clar_ants1InverseWarp.nii.gz

  # out warp hres clar
  regorgclar="${regdirfinal}"/clar_${atlas}_space.nii.gz

  if [[ "${warphres}" == 1 ]]; then
    warpinclaratlas "${inclar}" "${ort}" Cubic uint "${ortinclar}" "${atlashres}" \
      "${initform}" "${antsaff}" "${antsinvwarp}" "${regorgclar}"
  fi

  #---------------------------

  # 5) Create Tiled Mosaic

  clipped="${regdir}"/clar_downsample_res${vox}um_int_clipped.nii.gz
  if [[ "${atlas}" == "allen" ]]; then
    custom_lut="${atlasdir}"/ara/ara_ants_lut.txt
  elif [[ "${atlas}" == "waxholm" ]]; then
    custom_lut="${atlasdir}"/waxholm/waxholm_ants_lut.txt
  fi
  rgb_lbls="${regdir}"/"${lblsname}"_clar_downsample_rgb.nii.gz
  lbl_mask="${regdir}"/"${lblsname}"_clar_downsample_mask.nii.gz
  mosaic="${regdirfinal}"/${atlas}_labels_to_clar_mosaic.png

  if [[ "${savefig}" == 1 ]]; then
    createtiledimg "${smclarres}" "${clipped}" "${wrplbls}" "${rgb_lbls}" "${lbl_mask}" "${custom_lut}" "${mosaic}" "${hemi}"
  fi

}

#--------------------

# call main function
main

# get script timing
END=$(date +%s)
DIFF=$((END - START))
DIFF=$((DIFF / 60))

miracl utils end_state -f "Registration and atlas labels warping" -t "$DIFF minutes"

# TODOs
# TODOlp: add settings file to read for pars

# create output file for successful completion
command="${vox}\n${ort}"
echo -e "${command}" >"${work_dir}/reg_final/reg_command.log"
