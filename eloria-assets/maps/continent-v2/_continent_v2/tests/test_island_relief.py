"""The far island silhouette stays aligned with the published walk lattice."""
import sys
import zlib
from pathlib import Path

import numpy as np
import pytest

V2 = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(V2))
import bake_island_relief as relief  # noqa: E402


def test_reduced_samples_keep_the_centre_and_lower_the_cliff():
    grid = np.full((31, 31, 4), (114, 83, 92, 130), dtype="f")
    grid[:, 18:, 3] = 0.0
    data = relief.reduce(grid)
    assert data.shape == (7, 7, 4)
    assert data.dtype == np.uint8
    assert data[3, 2].tolist() == [114, 83, 92, 130]
    assert data[3, 3].tolist() == [114, 83, 92, 82]
    assert data[3, 4].tolist() == [114, 83, 92, 0]


def test_reject_out_of_range_or_invalid_heights():
    for elevation in (300, np.inf, np.nan):
        grid = np.zeros((31, 31, 4), dtype="f")
        grid[..., 3] = elevation
        with pytest.raises(ValueError):
            relief.reduce(grid)


def test_lattice_and_packed_relief():
    width, height = relief.SIZE
    assert relief.STEP * 2 == 10 and relief.ORIGIN == (1, 4801)
    data = np.frombuffer(zlib.decompress(relief.OUT.read_bytes()), dtype=np.uint8)
    atlas = data.reshape(height, width, 4)
    assert not atlas[[0, -1], :, 3].any()
    assert not atlas[:, [0, -1], 3].any()
    # The high pass above Warrenmead must stand above the salt water.
    assert atlas[(7221 - 4801) // 10, (861 - 1) // 10, 3] > 145


def test_corrupt_or_missing_data_is_stale(tmp_path):
    output = tmp_path / "relief.bin"
    assert not relief.current(output, b"terrain")
    output.write_bytes(b"broken")
    assert not relief.current(output, b"terrain")
    output.write_bytes(zlib.compress(b"terrain", 1))
    assert relief.current(output, b"terrain")
    assert not relief.current(output, b"changed")
