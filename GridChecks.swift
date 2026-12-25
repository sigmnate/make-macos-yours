import AppKit

@main struct GridChecks {
  @MainActor static func main() {
    let small = CGSize(width: 164, height: 164)
    let medium = CGSize(width: 344, height: 164)
    let large = CGSize(width: 344, height: 344)
    let wide = CGSize(width: 704, height: 344)
    let tall = CGSize(width: 344, height: 704)
    for screen in NSScreen.screens {
      let current = DesktopGrid(screen: screen, neighbors: [])
      let first = current.place(size: small, near: nil)
      print(
        "screen", screen.frame, "surface", current.surface, "first", first, current.isFree(first))
      print(
        "first row",
        (0..<7).map { current.isFree(CGRect(x: 16 + 180 * $0, y: 904, width: 164, height: 164)) })
    }
    func slot(_ x: CGFloat, _ y: CGFloat, _ sz: CGSize) -> CGRect {
      CGRect(origin: CGPoint(x: x, y: y), size: sz)
    }
    for x: CGFloat in [-2048, 0, 1728] {
      for y: CGFloat in [-1250, 0, 1117] {
        let desk = CGRect(x: x + 16, y: y + 75, width: 1696, height: 993)
        let tiles = [
          slot(x + 16, y + 904, small), slot(x + 196, y + 904, medium),
          slot(x + 16, y + 724, small), slot(x + 196, y + 724, medium),
        ]
        let grid = DesktopGrid(surface: desk, neighbors: tiles)
        let empty = DesktopGrid(surface: desk, neighbors: [])
        for sz in [small, medium, large, wide, tall] {
          let centered = slot(
            (desk.midX - sz.width / 2).rounded(), (desk.midY - sz.height / 2).rounded(), sz)
          let near = centered.offsetBy(dx: 9, dy: -8)
          let held = empty.dragDestination(for: near, free: false)!
          precondition(held.frame == centered && empty.snap(frame: near) == near)
          precondition(held.x?.coordinate == centered.midX && held.y?.coordinate == centered.midY)
          precondition(held.x?.span == desk.minY...desk.maxY)
          precondition(held.y?.span == desk.minX...desk.maxX)
          precondition(held.x?.before == nil && held.x?.after == nil)
          precondition(held.y?.before == nil && held.y?.after == nil)
          let drift = centered.offsetBy(dx: 14, dy: -16)
          precondition(empty.dragDestination(for: drift, free: false, holding: held) == held)
          precondition(empty.dragDestination(for: drift, free: false)?.frame == drift)
          let release = centered.offsetBy(dx: 17, dy: -12)
          let slide = empty.dragDestination(for: release, free: false, holding: held)!
          precondition(slide.frame == centered.offsetBy(dx: 17, dy: 0))
          precondition(slide.x == nil && slide.y == held.y)
          let bypass = empty.dragDestination(for: near, free: true, holding: held)!
          precondition(bypass.frame == near && bypass.x == nil && bypass.y == nil)
          let expected = slot(x + 556, y + 1068 - sz.height, sz)
          precondition(grid.place(size: sz, near: nil) == expected)
          precondition(grid.snap(frame: expected.offsetBy(dx: 18, dy: -9)) == expected)
          let drag = expected.offsetBy(dx: 22, dy: -20)
          precondition(grid.destination(for: drag)?.guided == true)
          precondition(grid.destination(for: drag)?.frame == expected)
          precondition(grid.destination(for: drag, free: true)?.frame == drag)
          precondition(grid.destination(for: drag, free: true)?.guided == false)
          precondition(grid.isFree(expected))
          precondition(!grid.isFree(expected.offsetBy(dx: -1, dy: 0)))
          let corner = slot(desk.maxX - sz.width, desk.minY, sz)
          precondition(grid.snap(frame: corner.offsetBy(dx: -23, dy: 11)) == corner)
          precondition(grid.snap(frame: corner.offsetBy(dx: 129, dy: -281)) == corner)
        }
        let below = slot(x + 376, y + 544, small)
        precondition(grid.snap(frame: below.offsetBy(dx: 7, dy: -65)) == below)
        precondition(
          grid.snap(frame: below.offsetBy(dx: 0, dy: -90)) == below.offsetBy(dx: 0, dy: -90))
        let free = slot(x + 880, y + 501, small)
        precondition(grid.snap(frame: free) == free)
        precondition(grid.destination(for: free)?.guided == false)
        let partlyCovered = below.offsetBy(dx: 10, dy: 100)
        precondition(grid.destination(for: partlyCovered)?.guided == true)
        precondition(grid.destination(for: partlyCovered)?.frame == below)
        precondition(grid.isFree(grid.snap(frame: partlyCovered)))
        let edge = slot(desk.minX + 8, desk.minY + 200, small)
        precondition(grid.destination(for: edge)?.guided == true)
        precondition(grid.destination(for: edge)?.frame.minX == desk.minX)
        precondition(grid.destination(for: edge, free: true)?.frame == edge)
        let inside = grid.snap(frame: tiles[0])
        precondition(grid.isFree(inside))
        precondition(inside == slot(x + 16, y + 544, small))
        let cornerAlt = DesktopGrid(surface: desk, neighbors: [slot(x + 916, y + 310, small)])
        precondition(
          cornerAlt.snap(frame: slot(x + 367, y + 490, wide)) == slot(x + 376, y + 490, wide))
      }
    }
    print("PASS center guides on nine screen origins, five sizes, axis release and Option bypass")
    let field = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    let top = slot(104, 800, medium)
    let right = slot(1200, 124, large)
    let cross = DesktopGrid(surface: field, neighbors: [top, right])
    let aligned = slot(top.midX - 82, right.midY - 82, small)
    let nearby = aligned.offsetBy(dx: -9, dy: 6)
    let both = cross.dragDestination(for: nearby, free: false)!
    precondition(both.frame == aligned && both.x?.coordinate == top.midX)
    precondition(both.y?.coordinate == right.midY)
    precondition(both.x?.span.upperBound == top.maxY + 8)
    precondition(both.y?.span.upperBound == right.maxX + 8)
    precondition(both.x?.after == top.minY && both.y?.after == right.minX)
    let left = slot(14, aligned.minY, small)
    let bottom = slot(aligned.minX, 18, small)
    let surrounded = DesktopGrid(surface: field, neighbors: [top, right, left, bottom])
    let bounded = surrounded.dragDestination(for: aligned, free: false)!
    precondition(bounded.x?.before == bottom.maxY && bounded.x?.after == top.minY)
    precondition(bounded.y?.before == left.maxX && bounded.y?.after == right.minX)
    print("PASS alignment guides stop at the four facing widget edges")
    let changed = DesktopGrid(surface: field, neighbors: [top])
    let one = changed.dragDestination(for: nearby, free: false, holding: both)!
    precondition(one.x == both.x && one.y == nil && one.frame.midY == nearby.midY)
    let blocked = DesktopGrid(surface: field, neighbors: [top, right, aligned])
    let safe = blocked.dragDestination(for: nearby, free: false, holding: both)!
    precondition(blocked.isFree(safe.frame) && safe.frame != aligned)
    precondition(safe.x == nil || safe.y == nil)
    let gridAndGuide = changed.dragDestination(
      for: slot(aligned.minX + 6, top.minY - 180 + 4, small), free: false)!
    precondition(gridAndGuide.frame.midX == top.midX && gridAndGuide.x != nil)
    precondition(gridAndGuide.frame.maxY == top.minY - 16 && gridAndGuide.guided)
    print("PASS different-size neighbor centers, changing obstacles, two axes and macOS gutter")
    let packed = DesktopGrid(surface: slot(0, 0, large), neighbors: [slot(0, 0, large)])
    precondition(packed.dragDestination(for: slot(90, 90, small), free: false) == nil)
    precondition(packed.destination(for: slot(3, 5, small)) == nil)
    precondition(packed.destination(for: slot(3, 5, small), free: true) == nil)
    precondition(!packed.isFree(packed.place(size: small, near: nil)))
    precondition(!packed.isFree(packed.place(size: tall, near: CGPoint(x: 13, y: 42))))
    precondition(!packed.isFree(packed.snap(frame: slot(201, 103, medium))))
    precondition(!packed.isFree(packed.snap(frame: .null)))
    precondition(!packed.isFree(packed.place(size: .zero, near: nil)))
    let even = DesktopGrid(
      surface: slot(0, 0, large),
      neighbors: [slot(0, 180, small), slot(180, 0, small), slot(180, 180, small)])
    precondition(even.snap(frame: slot(170, 176, small)) == slot(0, 0, small))
    let skin = CGRect(x: 0, y: 0, width: 1099, height: 960)
    var neighbors = [CGRect]()
    for index in 0..<30 {
      let grid = DesktopGrid(surface: skin, neighbors: neighbors)
      let next = grid.place(size: small, near: nil)
      precondition(grid.isFree(next))
      precondition(next == slot(CGFloat(index % 6 * 180), CGFloat(796 - index / 6 * 180), small))
      neighbors.append(next)
    }
    let full = DesktopGrid(surface: skin, neighbors: neighbors)
    precondition(!full.isFree(full.place(size: small, near: nil)))
    print(
      "PASS 9 display positions, all card sizes, 4 native neighbors, exact-fit placement, 30 packed cards, empty and oversize errors"
    )
  }
}
