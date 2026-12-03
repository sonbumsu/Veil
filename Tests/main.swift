import CoreVideo
import Foundation

// Xcode 없이 돌리는 자체 테스트. `./build.sh test`로 실행해요.
// 화면 녹화·번역 없이 확인할 수 있는 순수 로직만 다뤄요.

var passed = 0, failed = 0

@MainActor func check(_ condition: Bool, _ message: @autoclosure () -> String, line: Int = #line) {
    if condition { passed += 1 } else { failed += 1; print("  ✗ \(message()) (main.swift:\(line))") }
}

@MainActor func test(_ name: String, _ body: @MainActor () -> Void) {
    print("• \(name)")
    body()
}

// MARK: - Similarity (깜빡임 방지)

test("글자 인식이 한두 글자 달라도 같은 글로 봄") {
    let candidates = ["Hello world, this is a test", "Completely different text"]
    check(Similarity.bestMatch(for: "Hel1o world, this is a test", in: candidates) == candidates[0], "Hel1o ≈ Hello")
    check(Similarity.bestMatch(for: "Hello world, this is a tesl", in: candidates) == candidates[0], "끝 글자 오인식")
}

test("숫자가 다르면 다른 글") {
    check(Similarity.bestMatch(for: "Chapter 12 begins", in: ["Chapter 13 begins"]) == nil, "12화 ≠ 13화")
    check(Similarity.bestMatch(for: "Chapter 12 begins", in: ["Chapter 12 begins"]) == "Chapter 12 begins", "같은 숫자")
}

test("짧거나 많이 다른 글은 맞추지 않음") {
    check(Similarity.bestMatch(for: "abc", in: ["abc"]) == nil, "4글자 미만")
    check(Similarity.bestMatch(for: "The quick brown fox", in: ["Lorem ipsum dolor sit"]) == nil, "전혀 다름")
    check(Similarity.bestMatch(for: "Hello world", in: ["Hello world and many more words here"]) == nil, "길이 차이가 큼")
}

test("여러 후보 중 가장 비슷한 것") {
    let c = ["Settings and privacy", "Settings and privacy policy"]
    check(Similarity.bestMatch(for: "Settings and privaey", in: c) == c[0], "가장 가까운 후보")
}

// MARK: - ParagraphBuilder (문단 묶기)

func line(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> TextLine {
    TextLine(text: text, rect: CGRect(x: x, y: y, width: w, height: h))
}

test("가까운 가로줄은 한 문단으로 이어 붙임") {
    let ps = ParagraphBuilder.build(from: [
        line("second line", 100, 120, 300, 20),
        line("First line", 100, 100, 300, 20),
    ])
    check(ps.count == 1, "문단 1개, 실제 \(ps.count)")
    check(ps.first?.text == "First line second line", "위에서 아래 순서로 띄어 붙임: \(ps.first?.text ?? "-")")
    check(ps.first?.rect == CGRect(x: 100, y: 100, width: 300, height: 40), "두 줄을 감싸는 영역")
    check(ps.first?.isVertical == false, "가로쓰기")
}

test("멀리 떨어지거나 크기가 다른 줄은 다른 문단") {
    let far = ParagraphBuilder.build(from: [line("Title", 100, 100, 200, 20), line("Body", 100, 300, 200, 20)])
    check(far.count == 2, "간격이 크면 분리")
    let big = ParagraphBuilder.build(from: [line("Big title", 100, 100, 300, 40), line("small", 100, 142, 300, 14)])
    check(big.count == 2, "글자 크기가 다르면 분리")
    let shifted = ParagraphBuilder.build(from: [line("Left", 100, 100, 200, 20), line("Right", 500, 122, 200, 20)])
    check(shifted.count == 2, "왼쪽 정렬이 다르면 분리")
}

test("하이픈으로 끊긴 단어와 CJK는 띄어쓰기 없이 붙임") {
    let hy = ParagraphBuilder.build(from: [line("transla-", 0, 0, 200, 20), line("tion works", 0, 22, 200, 20)])
    check(hy.first?.text == "translation works", "하이픈: \(hy.first?.text ?? "-")")
    let ja = ParagraphBuilder.build(from: [line("今日は", 0, 0, 200, 20), line("いい天気", 0, 22, 200, 20)])
    check(ja.first?.text == "今日はいい天気", "일본어: \(ja.first?.text ?? "-")")
}

test("세로쓰기 열은 오른쪽에서 왼쪽으로 묶음") {
    let ps = ParagraphBuilder.build(from: [
        line("いい天気", 170, 100, 20, 120),
        line("今日は", 200, 100, 20, 90),
    ])
    check(ps.count == 1, "열 2개 → 문단 1개, 실제 \(ps.count)")
    check(ps.first?.isVertical == true, "세로쓰기로 인식")
    check(ps.first?.text == "今日はいい天気", "오른쪽 열 먼저: \(ps.first?.text ?? "-")")
}

// MARK: - LivePipeline.bands (다시 읽을 띠)

test("바뀐 곳을 최소 높이의 띠로 바꾸고 화면 안에 맞춤") {
    let b = LivePipeline.bands(for: [CGRect(x: 0, y: 500, width: 100, height: 10)], known: [], screenHeight: 1000)
    check(b.count == 1 && b[0].upperBound - b[0].lowerBound == 160, "최소 높이 160: \(b)")
    let top = LivePipeline.bands(for: [CGRect(x: 0, y: 0, width: 100, height: 10)], known: [], screenHeight: 1000)
    check(top.first?.lowerBound == 0 && top.first?.upperBound == 160, "위쪽 끝에서는 아래로 밀어 냄: \(top)")
    let bottom = LivePipeline.bands(for: [CGRect(x: 0, y: 995, width: 100, height: 5)], known: [], screenHeight: 1000)
    check(bottom.first?.upperBound == 1000 && bottom.first?.lowerBound == 840, "아래쪽 끝: \(bottom)")
}

test("겹치는 띠는 합치고, 걸친 문단은 통째로 넣음") {
    let merged = LivePipeline.bands(for: [CGRect(x: 0, y: 100, width: 10, height: 100),
                                          CGRect(x: 0, y: 180, width: 10, height: 100)],
                                    known: [], screenHeight: 1000)
    check(merged.count == 1, "겹치면 하나: \(merged)")
    let para = Paragraph(text: "p", rect: CGRect(x: 0, y: 150, width: 100, height: 300), fontSize: 12, isVertical: false)
    let grown = LivePipeline.bands(for: [CGRect(x: 0, y: 300, width: 10, height: 10)], known: [para], screenHeight: 1000)
    check(grown.first.map { $0.lowerBound <= 150 && $0.upperBound >= 450 } == true, "문단 전체 포함: \(grown)")
    check(LivePipeline.bands(for: [.zero], known: [], screenHeight: 1000).isEmpty, "빈 영역은 무시")
}

// MARK: - MotionEstimator (스크롤 따라가기)

let width = 256, height = 400

/// y에 따라 밝기가 불규칙하게 바뀌는 BGRA 화면. `shift`만큼 내용을 아래로 민다.
func makeFrame(shift: Int = 0, seed: Int = 1) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &pb)
    let buffer = pb!
    CVPixelBufferLockBaseAddress(buffer, [])
    let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
    let bpr = CVPixelBufferGetBytesPerRow(buffer)
    for y in 0..<height {
        let src = y - shift                             // 내용 좌표
        for x in 0..<width {
            var h = (src &* 73_856_093) ^ ((x / 16) &* 19_349_663) ^ (seed &* 83_492_791)
            h = (h ^ (h >> 13)) &* 1_274_126_177
            let v = UInt8(truncatingIfNeeded: h >> 7)
            let p = base + y * bpr + x * 4
            p[0] = v; p[1] = v; p[2] = v; p[3] = 255
        }
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return buffer
}

let region = CGRect(x: 0, y: 0, width: width, height: height)

test("같은 화면이면 그대로") {
    let a = RowProfile(makeFrame()), b = RowProfile(makeFrame())
    check(MotionEstimator.estimate(previous: a, current: b, region: region) == .unchanged, "unchanged")
}

test("내용이 아래·위로 움직이면 그만큼 스크롤로 판단") {
    let a = RowProfile(makeFrame())
    let down = MotionEstimator.estimate(previous: a, current: RowProfile(makeFrame(shift: 20)), region: region)
    check(down == .scrolled(dy: 20), "아래로 20px: \(down)")
    let up = MotionEstimator.estimate(previous: a, current: RowProfile(makeFrame(shift: -36)), region: region)
    check(up == .scrolled(dy: -36), "위로 36px: \(up)")
    let hinted = MotionEstimator.estimate(previous: a, current: RowProfile(makeFrame(shift: 20)), region: region, hint: 9)
    check(hinted == .scrolled(dy: 20), "직전 이동량 힌트가 있어도 같은 결과: \(hinted)")
}

test("전혀 다른 화면이면 바뀜") {
    let r = MotionEstimator.estimate(previous: RowProfile(makeFrame(seed: 1)),
                                     current: RowProfile(makeFrame(seed: 2)), region: region)
    check(r == .changed, "changed: \(r)")
}

test("크기가 다른 프레임은 바뀜") {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, 128, 128, kCVPixelFormatType_32BGRA, nil, &pb)
    let r = MotionEstimator.estimate(previous: RowProfile(makeFrame()), current: RowProfile(pb!), region: region)
    check(r == .changed, "changed: \(r)")
}

print(failed == 0 ? "\n\(passed)개 통과, 0개 실패" : "\n\(passed)개 통과, \(failed)개 실패")
exit(failed == 0 ? 0 : 1)
