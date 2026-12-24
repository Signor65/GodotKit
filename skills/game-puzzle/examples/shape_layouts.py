"""The same approach for a shape puzzle, where the order of the actions doesn't matter: fill a board with pieces that can't be told apart.

An action puts one piece on free cells. Different orders of the same actions end in the same picture, so "one solution" can mean three things,
and this program counts each one by itself:
  orders    sequences of actions that fill the board
  layouts   finished pictures: the set of placements, without their order
  shapes    layouts that stay different when the board is turned or mirrored onto itself

  python shape_layouts.py [--max-steps N]      prints one JSON object for each sample board; exit code 0, or 3 if a search was stopped

Cells are whole numbers, so "fits" is exact. A piece is a set of cells; it may be turned but not mirrored.
"""
import argparse
import json
import sys

DOMINO = ((0, 0), (1, 0))
CORNER = ((0, 0), (1, 0), (0, 1))
# name: free cells, piece. Pieces are used until the board is full.
BOARDS = {
    "2x3, dominoes": ([(x, y) for x in range(3) for y in range(2)], DOMINO),
    "2x3, corners": ([(x, y) for x in range(3) for y in range(2)], CORNER),
    "1x4, dominoes": ([(x, 0) for x in range(4)], DOMINO),
    "1x3, dominoes": ([(x, 0) for x in range(3)], DOMINO),
}
TURNS = [lambda x, y: (x, y), lambda x, y: (-y, x), lambda x, y: (-x, -y), lambda x, y: (y, -x)]
MIRRORED = TURNS + [lambda x, y: (-x, y), lambda x, y: (y, x), lambda x, y: (x, -y), lambda x, y: (-y, -x)]


class Stopped(Exception):
    pass


def moved_to_corner(cells):
    left, top = min(x for x, _ in cells), min(y for _, y in cells)
    return frozenset((x - left, y - top) for x, y in cells)


def placements(board, piece):
    """Every way to put the piece on the empty board, each once: a turned domino that covers the same cells is the same placement."""
    found = set()
    for turn in TURNS:
        cells = moved_to_corner([turn(x, y) for x, y in piece])
        for to_x, to_y in {(x - a, y - b) for x, y in board for a, b in cells}:
            put = frozenset((x + to_x, y + to_y) for x, y in cells)
            if put <= board:
                found.add(put)
    return sorted(found, key=sorted)


def count_orders(board, moves, tick):
    """Plays every legal action in every state, as a player could. Returns the number of orders for each finished layout."""
    orders = {}

    def play(free, placed):
        if not free:
            layout = frozenset(placed)
            orders[layout] = orders.get(layout, 0) + 1
        for move in moves:
            tick()
            if move <= free:
                play(free - move, placed + [move])
    play(board, [])
    return orders


def find_layouts(board, moves, tick):
    """Always covers the first free cell next. Something has to cover it, so nothing is missed; and only one placement of a layout does, so no
    layout comes twice. That removes the order without a list of layouts seen before."""
    found = []

    def cover(free, placed):
        if not free:
            found.append(frozenset(placed))
            return
        first = min(free)
        for move in moves:
            tick()
            if first in move and move <= free:
                cover(free - move, placed + [move])
    cover(board, [])
    return found


def board_symmetries(board):
    """Only turns and mirrorings that map this board onto itself. Mirroring is allowed for the finished picture if the player sees both as the same
    puzzle, although a piece can't be mirrored. Leave it out where gravity, colours or a start corner make them different."""
    maps = []
    for turn in MIRRORED:
        turned = [turn(x, y) for x, y in board]
        left, top = min(x for x, _ in turned), min(y for _, y in turned)
        if frozenset((x - left, y - top) for x, y in turned) == moved_to_corner(board):
            maps.append(lambda x, y, turn=turn, left=left, top=top: (turn(x, y)[0] - left, turn(x, y)[1] - top))
    return maps


def picture(layout):
    return sorted(sorted(map(list, put)) for put in layout)


def answer(name, max_steps):
    cells, piece = BOARDS[name]
    board, steps = frozenset(cells), 0

    def tick():
        nonlocal steps
        if steps >= max_steps:
            raise Stopped
        steps += 1
    moves = placements(board, piece)
    result = {"model": "fill-the-board/1", "board": name, "bounds": {"max_steps": max_steps}}
    try:
        orders, layouts = count_orders(board, moves, tick), find_layouts(board, moves, tick)
    except Stopped:
        return {**result, "complete": False, "outcome": "unknown", "counts": None, "layouts": None}
    if set(orders) != set(layouts) or len(set(layouts)) != len(layouts):
        raise AssertionError(f"{name}: the two searches disagree")
    maps = board_symmetries(board)
    shapes = {min(json.dumps(picture([[go(x, y) for x, y in put] for put in layout])) for go in maps) for layout in layouts}
    return {**result, "complete": True, "outcome": {0: "impossible", 1: "unique layout"}.get(len(layouts), "several layouts"),
            "counts": {"orders": sum(orders.values()), "layouts": len(layouts), "shapes": len(shapes)}, "layouts": sorted(map(picture, layouts))}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--max-steps", type=int, default=100_000, help="for each board")
    limit = parser.parse_args().max_steps
    answers = [answer(name, limit) for name in BOARDS]
    for one in answers:
        print(json.dumps(one))
    return 0 if all(one["complete"] for one in answers) else 3


if __name__ == "__main__":
    sys.exit(main())
