import CoreGraphics
import XCTest
@testable import MidstileCore

final class GentleArrangeTests: XCTestCase {
    private let area = CGRect(x: 0, y: 0, width: 1000, height: 600)

    private func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    // MARK: - One and two windows

    func testEmptyInput() {
        // Act
        let arranged = GentleArrange.arrange([], in: area)

        // Assert
        XCTAssertEqual(arranged, [])
    }

    func testOneWindowStaysWhereItIs() {
        // Arrange
        let window = rect(300, 200, 400, 300)

        // Act
        let arranged = GentleArrange.arrange([window], in: area)

        // Assert
        XCTAssertEqual(arranged, [window])
    }

    func testOneWindowOutsideTheAreaIsMovedInWithItsSize() {
        // Arrange
        let window = rect(800, -50, 400, 300)

        // Act
        let arranged = GentleArrange.arrange([window], in: area)

        // Assert
        XCTAssertEqual(arranged, [rect(600, 0, 400, 300)])
    }

    func testTwoLargeWindowsTakeOppositeCorners() {
        // Arrange: 700 + 700 > 1000 and 400 + 400 > 600, so nothing can be
        // pulled together.
        let windows = [rect(100, 50, 700, 400), rect(120, 70, 700, 400)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged, [rect(0, 0, 700, 400), rect(300, 200, 700, 400)])
        XCTAssertEqual(GentleArrange.stackingOrder(of: arranged), [0, 1], "the lower window is in front")
    }

    func testTwoWindowsTakeTheDiagonalNearerToThem() {
        // Arrange: one window near the top-right corner, one near the
        // bottom-left one.
        let windows = [rect(250, 20, 700, 400), rect(40, 150, 700, 400)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged, [rect(300, 0, 700, 400), rect(0, 200, 700, 400)])
    }

    func testTwoSmallWindowsMeetInTheMiddleWithTheSpaceAround() {
        // Arrange: 300 + 300 < 1000 and 200 + 200 < 600.
        let windows = [rect(0, 0, 300, 200), rect(10, 10, 300, 200)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert: the windows touch at the centre of the area.
        XCTAssertEqual(arranged, [rect(200, 100, 300, 200), rect(500, 300, 300, 200)])
        XCTAssertEqual(GentleArrange.totalOverlap(arranged), 0)
    }

    func testOnlyTheDirectionWithRoomIsPulledTogether() {
        // Arrange: 400 + 400 < 1000, but 400 + 400 > 600.
        let windows = [rect(0, 0, 400, 400), rect(10, 10, 400, 400)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert: side by side around x = 500, still at the top and bottom.
        XCTAssertEqual(arranged, [rect(100, 0, 400, 400), rect(500, 200, 400, 400)])
    }

    // MARK: - Three and four windows

    func testFourLargeWindowsGoToTheCornersNearestToThem() {
        // Arrange: given in the order bottom-right, top-left, bottom-left,
        // top-right.
        let windows = [
            rect(350, 150, 600, 350),
            rect(30, 20, 600, 350),
            rect(60, 200, 600, 350),
            rect(380, 40, 600, 350)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged, [
            rect(400, 250, 600, 350),
            rect(0, 0, 600, 350),
            rect(0, 250, 600, 350),
            rect(400, 0, 600, 350)
        ])
        XCTAssertEqual(GentleArrange.stackingOrder(of: arranged), [1, 3, 0, 2], "the two lower windows are in front of the two upper ones")
    }

    func testFourSmallWindowsMeetAtOnePointAndAreCentred() {
        // Arrange: the left column is 300 wide, the right one 200; the top
        // row is 200 high, the bottom one 100.
        let windows = [
            rect(0, 0, 300, 200),
            rect(800, 0, 200, 150),
            rect(0, 500, 250, 100),
            rect(800, 500, 200, 100)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert: the group is 500 x 300, so it starts at (250, 150) and the
        // windows meet at (550, 350).
        XCTAssertEqual(arranged, [
            rect(250, 150, 300, 200),
            rect(550, 200, 200, 150),
            rect(300, 350, 250, 100),
            rect(550, 350, 200, 100)
        ])
        XCTAssertEqual(GentleArrange.totalOverlap(arranged), 0)
    }

    func testThreeWindowsLeaveTheCornerFarthestFromThemEmpty() {
        // Arrange: nothing is near the bottom-right corner.
        let windows = [rect(20, 10, 600, 350), rect(380, 30, 600, 350), rect(10, 240, 600, 350)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged, [rect(0, 0, 600, 350), rect(400, 0, 600, 350), rect(0, 250, 600, 350)])
    }

    func testThreeWindowsGoToTheNearestCornersEvenWhenOthersOverlapLess() {
        // Arrange: with the first window at the bottom right the windows
        // would overlap less, but it is at the top left now.
        let display = rect(0, 0, 1470, 890)
        let windows = [rect(40, 30, 900, 600), rect(500, 60, 800, 500), rect(80, 250, 700, 550)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: display)

        // Assert
        XCTAssertEqual(arranged, [rect(0, 0, 900, 600), rect(670, 0, 800, 500), rect(0, 340, 700, 550)])
    }

    func testWindowsAreNeverResized() {
        // Arrange: far too large to fit next to each other.
        let windows = [rect(0, 0, 900, 550), rect(0, 0, 900, 550), rect(0, 0, 900, 550), rect(0, 0, 900, 550)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged.map(\.size), windows.map(\.size))
        XCTAssertEqual(Set(arranged.map(\.origin.x)), [0, 100])
        XCTAssertEqual(Set(arranged.map(\.origin.y)), [0, 50])
    }

    func testWindowLargerThanTheAreaStartsAtItsTopLeftCorner() {
        // Arrange
        let windows = [rect(-200, -100, 1500, 800), rect(100, 100, 300, 200)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged[0], rect(0, 0, 1500, 800))
        XCTAssertEqual(arranged[1].size, CGSize(width: 300, height: 200))
    }

    func testPullingTogetherDoesNotDependOnTheOrderOfTheWindows() {
        // Arrange: bottom-right, bottom-left, top-right, top-left.
        let windows = [
            rect(800, 500, 200, 100),
            rect(0, 500, 250, 100),
            rect(800, 0, 200, 150),
            rect(0, 0, 300, 200)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert: the same places as when they are given from the top left.
        XCTAssertEqual(arranged, [
            rect(550, 350, 200, 100),
            rect(300, 350, 250, 100),
            rect(550, 200, 200, 150),
            rect(250, 150, 300, 200)
        ])
    }

    func testPullingOneDirectionKeepsEachWindowOnItsSide() {
        // Arrange: left column first, then the right one. Each column is
        // 600 high, so only the columns can move together.
        let windows = [
            rect(0, 0, 400, 350),
            rect(0, 350, 400, 250),
            rect(600, 0, 400, 250),
            rect(600, 250, 400, 350)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged, [
            rect(100, 0, 400, 350),
            rect(100, 350, 400, 250),
            rect(500, 0, 400, 250),
            rect(500, 250, 400, 350)
        ])
        XCTAssertEqual(GentleArrange.totalOverlap(arranged), 0)
    }

    func testTwoWindowsGivenFromTheBottomRightStayOnTheirSides() {
        // Arrange
        let display = rect(0, 25, 1470, 890)
        let windows = [rect(1000, 550, 400, 300), rect(60, 60, 400, 300)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: display)

        // Assert
        XCTAssertEqual(arranged, [rect(735, 470, 400, 300), rect(335, 170, 400, 300)])
    }

    func testRowsAreNotMovedTogetherWhenThatHidesATitleBar() {
        // Arrange: the windows overlap sideways. With the bottom row moved up
        // its two windows would start at the same height, and the left one
        // would cover the title bar of the right one.
        let display = rect(0, 25, 1470, 890)
        let windows = [
            rect(0, 25, 900, 300),
            rect(570, 25, 900, 300),
            rect(0, 615, 900, 300),
            rect(570, 515, 900, 400)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: display)

        // Assert: nothing moves.
        XCTAssertEqual(arranged, windows)
    }

    // MARK: - Five windows and more

    func testWindowsChangePlacesWhenThatShowsMoreOfTheTitleBars() {
        // Arrange: each window at the place nearest to it leaves a third of
        // one title bar covered; with two of them exchanged none is.
        let windows = [
            rect(0, 100, 600, 100),
            rect(300, 100, 300, 300),
            rect(200, 50, 600, 200),
            rect(500, 350, 400, 100),
            rect(200, 450, 500, 100)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(GentleArrange.hiddenTitles(of: arranged, backToFront: GentleArrange.stackingOrder(of: arranged)), 0)
        XCTAssertEqual(arranged.map(\.size), windows.map(\.size))
    }

    func testFifthLargeWindowGoesToTheMiddleOfASideEdge() {
        // Arrange: at the top or bottom edge it would lie over the title bars
        // of two corner windows; at a side edge it is a step below one.
        let windows = [
            rect(0, 0, 600, 350),
            rect(400, 0, 600, 350),
            rect(0, 250, 600, 350),
            rect(400, 250, 600, 350),
            rect(30, 110, 600, 350)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(Array(arranged[0..<4]), Array(windows[0..<4]))
        XCTAssertEqual(arranged[4], rect(0, 125, 600, 350))
        XCTAssertEqual(GentleArrange.stackingOrder(of: arranged), [0, 1, 4, 2, 3])
    }

    func testTitleBarsCountMoreThanOverlap() {
        // Arrange: in the middle of the top or bottom edge the fifth window
        // would overlap the others less, but it would cover title bars.
        let display = rect(0, 0, 1920, 1080)
        let windows = [
            rect(0, 0, 900, 600),
            rect(1020, 0, 900, 600),
            rect(0, 480, 900, 600),
            rect(1020, 480, 900, 600),
            rect(500, 230, 900, 600)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: display)

        // Assert: at a side edge, half way down.
        XCTAssertEqual(arranged[4].minY, 240)
        XCTAssertTrue([0, 1020].contains(arranged[4].minX), "\(arranged[4])")
        XCTAssertEqual(GentleArrange.hiddenTitles(of: arranged, backToFront: GentleArrange.stackingOrder(of: arranged)), 0)
    }

    func testSmallWindowsFillTheTopAndBottomEdgesWithoutOverlap() {
        // Arrange: three windows fit next to each other and two rows fit
        // above each other, so nothing has to overlap.
        let windows: [CGRect] = (0..<6).map { index in
            rect(CGFloat(index) * 20, CGFloat(index) * 20, 300, 250)
        }

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(GentleArrange.totalOverlap(arranged), 0)
        XCTAssertEqual(Set(arranged.map(\.origin.x)), [0, 350, 700])
        XCTAssertEqual(Set(arranged.map(\.origin.y)), [0, 350])
    }

    func testEveryWindowOfALargeSetTouchesAnEdgeAndKeepsItsSize() {
        // Arrange
        let windows: [CGRect] = (0..<9).map { index in
            let x = CGFloat((index * 137) % 500)
            let y = CGFloat((index * 71) % 250)
            return rect(x, y, CGFloat(380 + index * 15), CGFloat(280 + index * 10))
        }

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged.map(\.size), windows.map(\.size))
        for frame in arranged {
            XCTAssertTrue(area.contains(frame), "\(frame)")
            let touches = frame.minX == area.minX || frame.maxX == area.maxX
                || frame.minY == area.minY || frame.maxY == area.maxY
            XCTAssertTrue(touches, "\(frame) is not at an edge")
        }
        XCTAssertEqual(GentleArrange.stackingOrder(of: arranged).sorted(), Array(0..<9))
    }

    func testCornersAreAllTakenFromFiveWindowsOn() {
        // Arrange
        let windows: [CGRect] = (0..<7).map { index in
            rect(CGFloat(index * 30), CGFloat(index * 20), 500, 300)
        }

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        let origins = Set(arranged.map { [$0.minX, $0.minY] })
        for corner in [[0, 0], [500, 0], [0, 300], [500, 300]] as [[CGFloat]] {
            XCTAssertTrue(origins.contains(corner), "no window at \(corner)")
        }
    }

    func testManyWindowsAreArrangedWithAFewHundredLayouts() {
        // Arrange
        let windows: [CGRect] = (0..<40).map { index in
            let x = CGFloat((index * 53) % 600)
            let y = CGFloat((index * 31) % 300)
            return rect(x, y, 400, 300)
        }

        // Act
        let layouts = GentleArrange.layouts(count: 40)
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert: every way to split 36 windows over four edges would be
        // 9139 layouts.
        XCTAssertLessThan(layouts.count, 500)
        XCTAssertTrue(layouts.allSatisfy { $0.count == 40 })
        XCTAssertEqual(arranged.map(\.size), windows.map(\.size))
        XCTAssertTrue(arranged.allSatisfy(area.contains))
    }

    func testWindowsDoNotChangePlacesForOnePointOfATitleBar() {
        // Arrange: the 781 point wide window covers one point of the title
        // bar next to it. A small window in its corner would free that point
        // and overlap the others half as much again.
        let display = rect(0, 25, 1470, 890)
        let windows = [
            rect(245, 144, 865, 653),
            rect(541, 377, 319, 221),
            rect(381, 32, 781, 261),
            rect(678, 313, 898, 515),
            rect(794, 160, 690, 448)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: display)

        // Assert: the wide window keeps the top-left corner.
        XCTAssertEqual(arranged[2].origin, CGPoint(x: 0, y: 25))
    }

    func testWindowsDoNotChangePlacesForLessOverlapAlone() {
        // Arrange: with the two top windows exchanged the windows would
        // overlap a tenth less, and no title bar would gain anything.
        let display = rect(0, 0, 1920, 1050)
        let windows = [
            rect(40, 30, 900, 600),
            rect(900, 60, 800, 500),
            rect(80, 400, 700, 550),
            rect(1000, 450, 850, 560),
            rect(300, 150, 880, 580),
            rect(700, 250, 640, 480)
        ]

        // Act
        let arranged = GentleArrange.arrange(windows, in: display)

        // Assert: both stay in the corner near them.
        XCTAssertEqual(arranged[0].origin, CGPoint(x: 0, y: 0))
        XCTAssertEqual(arranged[1].origin, CGPoint(x: 1120, y: 0))
    }

    func testEveryWayToSplitFewWindowsOverTheEdgesIsALayout() {
        // Act
        let splits = GentleArrange.edgeSplits(extra: 2)

        // Assert: 2 windows over 4 edges.
        XCTAssertEqual(splits.count, 10)
        XCTAssertEqual(Set(splits.map { [$0.left, $0.right, $0.top, $0.bottom] }).count, 10)
        XCTAssertTrue(splits.allSatisfy { $0.left + $0.right + $0.top + $0.bottom == 2 })
    }

    func testManyWindowsOnOnePairOfEdgesAreSplitEvenly() {
        // Act
        let splits = GentleArrange.edgeSplits(extra: 13)

        // Assert: 13 on the sides is 7 + 6 or 6 + 7; 12 on the sides and 1
        // elsewhere is every split of 12.
        XCTAssertEqual(splits.filter { $0.left + $0.right == 13 }.map { [$0.left, $0.right] }, [[7, 6], [6, 7]])
        XCTAssertEqual(splits.filter { $0.left + $0.right == 12 }.count, 13 * 2)
        XCTAssertTrue(splits.allSatisfy { $0.left + $0.right + $0.top + $0.bottom == 13 })
    }

    // MARK: - The result as a whole

    func testWindowsStayInsideAnAreaWithFractions() {
        // Arrange
        let display = CGRect(x: 0.4, y: 0.6, width: 999.2, height: 599.2)
        let windows = [rect(100, 50, 700, 400), rect(120, 70, 700, 400)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: display)

        // Assert: the whole points inside the area are 1...999 and 1...599.
        XCTAssertEqual(arranged, [rect(1, 1, 700, 400), rect(299, 199, 700, 400)])
    }

    func testWindowWithAFractionInItsSizeDoesNotReachPastTheFarEdge() {
        // Arrange: 1000 - 700.4 is 299.6, which must not become 300.
        let windows = [rect(100, 50, 700.4, 400.4), rect(120, 70, 700.4, 400.4)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged, [rect(0, 0, 700.4, 400.4), rect(299, 199, 700.4, 400.4)])
    }

    func testFramesThatAreNotNumbersAreLeftAlone() {
        // Arrange
        let windows = [rect(0, 0, 400, 300), CGRect(x: CGFloat.nan, y: 0, width: 400, height: 300)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: area)

        // Assert
        XCTAssertEqual(arranged[0], windows[0])
        XCTAssertTrue(arranged[1].origin.x.isNaN)
    }

    func testAssignmentEndsWhenACostIsNotANumber() {
        // Arrange
        let costs: [[CGFloat]] = [[.nan, .nan], [1, 2]]

        // Act
        let chosen = GentleArrange.assignment(costs)

        // Assert
        XCTAssertEqual(chosen.sorted(), [0, 1])
    }

    func testResultIsTheSameEveryTimeAndWhenArrangedAgain() {
        // Arrange
        let sets: [[CGRect]] = [
            [rect(100, 50, 700, 400), rect(120, 70, 700, 400)],
            [rect(20, 10, 600, 350), rect(380, 30, 600, 350), rect(10, 240, 600, 350)],
            (0..<4).map { rect(CGFloat($0 * 40), CGFloat($0 * 30), 550, 320) },
            (0..<6).map { rect(CGFloat($0 * 40), CGFloat($0 * 30), 550, 320) }
        ]
        for windows in sets {
            // Act
            let first = GentleArrange.arrange(windows, in: area)
            let second = GentleArrange.arrange(windows, in: area)
            let again = GentleArrange.arrange(first, in: area)

            // Assert
            XCTAssertEqual(first, second)
            XCTAssertEqual(again, first, "arranging an arranged display moves nothing")
        }
    }

    func testAreaThatDoesNotStartAtZero() {
        // Arrange: a display to the left of and above the primary one.
        let offset = CGRect(x: -1000, y: -600, width: 1000, height: 600)
        let windows = [rect(-900, -550, 700, 400), rect(-880, -530, 700, 400)]

        // Act
        let arranged = GentleArrange.arrange(windows, in: offset)

        // Assert
        XCTAssertEqual(arranged, [rect(-1000, -600, 700, 400), rect(-700, -400, 700, 400)])
    }

    // MARK: - Stacking

    func testLowerWindowsAreInFront() {
        // Arrange
        let frames = [rect(0, 300, 400, 300), rect(0, 0, 400, 300), rect(0, 150, 400, 300)]

        // Act
        let order = GentleArrange.stackingOrder(of: frames)

        // Assert
        XCTAssertEqual(order, [1, 2, 0])
    }

    func testAtTheSameHeightTheNarrowerWindowIsInFront() {
        // Arrange: the narrow window has the larger area. Behind the wide
        // one its whole title bar would be covered.
        let frames = [rect(0, 0, 200, 500), rect(0, 0, 400, 200)]

        // Act
        let order = GentleArrange.stackingOrder(of: frames)

        // Assert
        XCTAssertEqual(order, [1, 0])
    }

    func testHiddenTitlesCountsTheCoveredShareOfEachTitleBar() {
        // Arrange: the front window covers the right half of the back
        // window's title bar; the third window starts below both title bars.
        let frames = [rect(0, 0, 400, 300), rect(200, 0, 400, 300), rect(0, 100, 600, 300)]

        // Act
        let hidden = GentleArrange.hiddenTitles(of: frames, backToFront: [0, 1, 2])

        // Assert
        XCTAssertEqual(hidden, 0.5, accuracy: 0.0001)
    }

    func testHiddenTitlesCountsACoveredStretchOnce() {
        // Arrange: the two front windows cover 200...400 and 100...300 of
        // the first title bar, so 100 points are covered twice.
        let frames = [rect(0, 0, 400, 300), rect(200, 0, 400, 300), rect(100, 10, 200, 300)]

        // Act
        let hidden = GentleArrange.hiddenTitles(of: frames, backToFront: [0, 1, 2])

        // Assert: 300 of 400 points of the first title bar, and 100 of 400
        // of the second.
        XCTAssertEqual(hidden, 0.75 + 0.25, accuracy: 0.0001)
    }

    // MARK: - Assignment

    func testAssignmentFindsTheSmallestSum() {
        // Arrange: taking the smallest cost of each row in turn gives 1 + 6.
        let costs: [[CGFloat]] = [[1, 2], [2, 6]]

        // Act
        let chosen = GentleArrange.assignment(costs)

        // Assert
        XCTAssertEqual(chosen, [1, 0])
    }

    func testAssignmentMatchesTryingEveryOrder() {
        // Arrange
        var seed: UInt64 = 42
        func next() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 33) % 1000)
        }
        for size in 1...6 {
            let costs = (0..<size).map { _ in (0..<size).map { _ in next() } }

            // Act
            let chosen = GentleArrange.assignment(costs)

            // Assert
            XCTAssertEqual(Set(chosen).count, size, "every column is taken once")
            let sum = chosen.enumerated().reduce(CGFloat(0)) { $0 + costs[$1.offset][$1.element] }
            XCTAssertEqual(sum, smallestSum(costs), "size \(size)")
        }
    }

    private func smallestSum(_ costs: [[CGFloat]]) -> CGFloat {
        func search(_ row: Int, _ used: Set<Int>) -> CGFloat {
            guard row < costs.count else { return 0 }
            return costs.indices.filter { !used.contains($0) }
                .map { costs[row][$0] + search(row + 1, used.union([$0])) }
                .min() ?? 0
        }
        return search(0, [])
    }
}
