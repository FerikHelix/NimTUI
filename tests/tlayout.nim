import std/unittest
import nimtui

suite "layout":
  test "vertical length + fill":
    let rows = rect(0, 0, 80, 24).split(vertical,
                                        [length(3), fill(), length(1)])
    check rows.len == 3
    check rows[0] == rect(0, 0, 80, 3)
    check rows[1] == rect(0, 3, 80, 20)
    check rows[2] == rect(0, 23, 80, 1)

  test "horizontal percent + fill":
    let cols = rect(0, 0, 100, 10).split(horizontal,
                                         [percent(30), fill()])
    check cols[0].width == 30
    check cols[1].x == 30
    check cols[1].width == 70

  test "fill weights share proportionally":
    let cols = rect(0, 0, 90, 10).split(horizontal,
                                        [fill(1), fill(2)])
    check cols[0].width == 30
    check cols[1].width == 60

  test "spacing consumes cells between segments":
    let cols = rect(0, 0, 52, 10).split(horizontal, [fill(), fill()],
                                        spacing = 2)
    check cols[0].width == 25
    check cols[1].x == 27
    check cols[1].width == 25

  test "overflow shrinks proportionally and sums exactly":
    let rows = rect(0, 0, 10, 10).split(vertical,
                                        [length(8), length(8)])
    check rows[0].height + rows[1].height == 10
    check rows[0].height == 5
    check rows[1].height == 5

  test "min absorbs leftover without fill":
    let cols = rect(0, 0, 50, 10).split(horizontal,
                                        [length(10), minSize(10)])
    check cols[0].width == 10
    check cols[1].width == 40

  test "max is capped when fill exists":
    let cols = rect(0, 0, 50, 10).split(horizontal,
                                        [maxSize(10), fill()])
    check cols[0].width == 10
    check cols[1].width == 40

  test "inner margins clamp":
    check rect(0, 0, 10, 10).inner(2, 1) == rect(2, 1, 6, 8)
    check rect(0, 0, 3, 3).inner(5, 5).isEmpty

  test "offset rect split keeps origin":
    let rows = rect(5, 7, 20, 10).split(vertical, [length(4), fill()])
    check rows[0] == rect(5, 7, 20, 4)
    check rows[1] == rect(5, 11, 20, 6)
