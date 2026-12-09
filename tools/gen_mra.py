#!/usr/bin/env python3
"""Generate MRAs for the ChampionBaseball core straight from MAME source. Engine: RodimusCoresMaster_MiSTer/tools/mra_lib.py
(its docstring has the release layout, the ioctl index map and the game-ID block).

Usage:
    gen_mra.py <releases_dir> [set ...]      (no sets: every supported set)
    gen_mra.py --check                       every GAME() in DRIVERS accounted for, every ROM_START parsed
"""
import sys
sys.path.insert(0, "/Work/Projects/RodimusCoresMaster_MiSTer/tools")
import mra_lib


def p2_in_p1_order(ports):
    """P2 = P1's bit layout with player 2 (the core's input wiring since the first release; MAME's P2 is the cocktail
    board order: B2 bit 0, B3 bit 1, B1 bit 3, Down / Right / Left / Up bits 4-7). Owner decision pending: drop this
    rewrite to take MAME's order."""
    p2 = [dict(f, player=2) if f["kind"] == "input" and f.get("player") == 1 else dict(f) for f in ports["P1"]]
    return {**ports, "P2": p2}


class Core(mra_lib.Core):
    RBF = "ChampionBaseball"
    DRIVERS = ["champbas.cpp"]
    MACRO_HEADERS = []
    CLK_HZ, FRAME_HZ = 49_152_000, 49_152_000 / 8 / (384 * 264)   # CLK_49M; pixel = clk / 8, raster 384 x 264
    ART_NATIVE = (256, 224)                                          # visible H 0-255, V 16-239
    REGIONS = {                                                      # index 0 layout (championbaseball_dispatcher.sv)
        "maincpu":        (0x00000, 0x8000),                         # main Z80 (champbb2 loads up to 0x7FFF)
        "audiocpu":       (0x08000, 0x10000),                        # sound Z80, full 64K address
        "gfx1":           (0x18000, 0x4000),                         # chars + sprites, planes 0 (+ exctsccr 6_c5 at 0x2000)
        "gfx2":           (0x1C000, 0x2000),                         # chars + sprites, plane 1
        "gfx3":           (0x1E000, 0x2000),                         # exctsccr family 4bpp sprites
        "alpha_8201:mcu": (0x20000, 0x2000),                         # ALPHA-8201 / 8302 / 8303 program
        "proms":          (0x22000, 0x0400),                         # palette + colour lookup PROMs
    }
    ROM_PARALLEL = {                                                 # every region is its own dpram_dc, read concurrently
        "maincpu":        "main Z80 fetches every CPU cycle",
        "audiocpu":       "sound Z80 fetches while the main Z80 runs",
        "alpha_8201:mcu": "ALPHA MCU program, every MCU cycle",
        "proms":          "palette / colour lookup every pixel",
        "gfx1":           "video: plane 0 tiles + sprites (port A) and exctsccr plane 2 (port B) in the same clock",
        "gfx2":           "video: plane 1 tiles + sprites, same clock as gfx1",
        "gfx3":           "video: exctsccr 4bpp sprites, same clock as gfx1 / gfx2",
    }
    # variant = the board's set id (MAIN / VIDEO / SND decode on it)
    SUPPORTED = {
        ("talbot", "empty_init"): 0x07,
        ("champbas", "init_champbas"): 0x00, ("champbasj", "init_champbas"): 0x01,
        ("champbasja", "init_champbas"): 0x02, ("champbasjb", "init_champbas"): 0x03,
        ("champbb2", "init_champbas"): 0x04, ("champbb2j", "init_champbas"): 0x05,
        ("exctsccr", "init_exctsccr"): 0x08, ("exctscc2", "init_exctsccr"): 0x09, ("exctsccrb", "init_exctsccr"): 0x0A,
    }
    SKIP = {"tbasebal": "MAME NOT_WORKING: 68705 protection MCU undumped (stubbed)"}
    HISCORE_SKIP = {"talbot", "champbas", "champbasj", "champbasja", "champbasjb", "champbb2", "champbb2j",
                    "exctsccr", "exctsccru", "exctsccra", "exctsccrj", "exctsccrjo", "exctsccrb", "exctscc2"}  # Build 4
    FOUR_PLAYERS = False
    PORTS = [("P1",), ("P2",), ("SYSTEM",), ("DSW",), ("UNUSED4",), ("UNUSED5",)]   # 6 slots = top level NP 6
    PORT_SLOTS = 6
    PORT_REWRITE = {m: p2_in_p1_order for m in ("talbot", "champbas", "champbasj", "champbasja", "champbasjb",
                                                  "champbb2", "champbb2j", "exctsccr", "exctscc2", "exctsccrb")}
    BUTTONS_BY_MACHINE = {
        **{m: {1: "Throw", 2: "Steal", 3: "Changes"}
           for m in ("champbas", "champbasj", "champbasja", "champbasjb", "champbb2", "champbb2j")},
        **{m: {1: "Kick", 2: "Chase"} for m in ("exctsccr", "exctscc2", "exctsccrb")},
    }
    DEFAULT_CATEGORY = "Sports"


if __name__ == "__main__":
    Core().main(sys.argv)
