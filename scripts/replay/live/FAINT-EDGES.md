# Faint edges on light desks

This branch is an experiment for Pagefin’s optional camera. The Build 9 IPA uses the [baseline](BUILD9.md) and keeps Apple Scanner as the default.

## Why change anything?

The original low-contrast test paired 72 printed targets with 72 blank controls. At a difference of six gray levels between the paper and the desk, Build 9 missed every printed sheet and every printed card. The same targets at 12 or 24 levels were captured correctly.

## Candidate change

When the ordinary fit is too weak, sample the outer border of the image. Only try stronger edge contrast when the whole sampled border has luminance between 160 and 250. This extra pass uses four times the original signal for the edge vote. The quality and stability checks use the original image. When in doubt the user can still press the shutter.

## Initial result

On [the same 144 generated scenes](candidate-contrast.csv), 12 of 12 faint sheets and 7 of 12 faint cards were captured correctly. At the two wider brightness gaps all 48 printed targets were recovered. All 72 matching blanks stayed idle. This is development data. Additional backgrounds, motion, noise levels, outlines on real video and the cost on a phone need testing before a release.
