import XCTest
@testable import TesseraCore

final class LayoutEngineTests: XCTestCase {
    let landscape = CGRect(x: 0, y: 25, width: 1470, height: 900)
    let portrait = CGRect(x: 1470, y: 0, width: 1080, height: 1920)

    func testCountsAndBounds() {
        for rect in [landscape, portrait] {
            for layout in Layout.allCases {
                for n in 0...8 {
                    let frames = LayoutEngine.frames(layout: layout, count: n, in: rect, ratio: 0.6, gap: 8)
                    XCTAssertEqual(frames.count, min(n, LayoutEngine.maxTiles))
                    for f in frames {
                        XCTAssertTrue(rect.contains(f), "\(layout) n=\(n) \(f) outside \(rect)")
                        XCTAssertGreaterThan(f.width, 50)
                        XCTAssertGreaterThan(f.height, 50)
                    }
                }
            }
        }
    }

    func testTilesNeverOverlap() {
        for rect in [landscape, portrait] {
            for layout in Layout.allCases {
                for n in 2...6 {
                    let frames = LayoutEngine.frames(layout: layout, count: n, in: rect, gap: 8)
                    for i in 0..<frames.count {
                        for j in (i + 1)..<frames.count {
                            XCTAssertFalse(frames[i].intersects(frames[j]), "\(layout) n=\(n) tiles \(i),\(j) overlap")
                        }
                    }
                }
            }
        }
    }

    func testSingleWindowFillsScreenInsideGap() {
        let f = LayoutEngine.frames(layout: .grid, count: 1, in: landscape, gap: 8)[0]
        XCTAssertEqual(f, landscape.insetBy(dx: 8, dy: 8))
    }

    func testGapIsUniform() {
        let f = LayoutEngine.frames(layout: .grid, count: 2, in: landscape, gap: 10)
        XCTAssertEqual(f[0].minX - landscape.minX, 10)
        XCTAssertEqual(f[1].minX - f[0].maxX, 10)
        XCTAssertEqual(landscape.maxX - f[1].maxX, 10)
    }

    func testGridFold() {
        let three = LayoutEngine.frames(layout: .grid, count: 3, in: landscape, gap: 0)
        XCTAssertEqual(three[0].height, landscape.height)          // primary keeps full height
        XCTAssertEqual(three[1].minX, three[2].minX)               // right half splits top/bottom
        XCTAssertLessThan(three[1].minY, three[2].minY)

        let four = LayoutEngine.frames(layout: .grid, count: 4, in: landscape, gap: 0)
        XCTAssertEqual(four[3].minX, four[0].minX)                 // fourth sits under the primary
        XCTAssertEqual(four[3].minY, four[0].maxY)

        let five = LayoutEngine.frames(layout: .grid, count: 5, in: landscape, gap: 0)
        XCTAssertEqual(five[0].height, landscape.height)           // primary keeps full height
        XCTAssertEqual(five[4].minX, five[1].minX)                 // 2x2 to its right
        XCTAssertEqual(five[4].minY, five[1].maxY)

        let six = LayoutEngine.frames(layout: .grid, count: 6, in: landscape, gap: 0)
        XCTAssertEqual(six[5].minX, six[0].minX)                   // sixth sits under the primary
        XCTAssertEqual(six[5].minY, six[0].maxY)
        XCTAssertEqual(six[2].maxX, landscape.maxX)
    }

    func testRatioAppliesAndClamps() {
        let wide = LayoutEngine.frames(layout: .side, count: 3, in: landscape, ratio: 0.6, gap: 0)
        XCTAssertEqual(wide[0].width, (landscape.width * 0.6).rounded())
        let clamped = LayoutEngine.frames(layout: .side, count: 2, in: landscape, ratio: 0.99, gap: 0)
        XCTAssertEqual(clamped[0].width, (landscape.width * 0.75).rounded())
    }

    func testPortraitPutsPrimaryOnTop() {
        for layout in Layout.allCases {
            let f = LayoutEngine.frames(layout: layout, count: 2, in: portrait, gap: 0)
            XCTAssertEqual(f[0].width, portrait.width, "\(layout)")
            XCTAssertEqual(f[1].minY, f[0].maxY, "\(layout)")
        }
    }
}
