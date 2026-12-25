import SwiftUI
import UniformTypeIdentifiers

// Render local examples once. The settings preview never reads the user's windows.
@MainActor enum SwitchExamples {
  static let items: [SwitchItem] = [
    ("Finder", studioText("Проекты", "Projects"), "/System/Library/CoreServices/Finder.app"),
    (
      studioText("Фото", "Photos"), studioText("Побережье", "Coast"),
      "/System/Applications/Photos.app"
    ),
    (
      studioText("Заметки", "Notes"), studioText("Путешествие", "Trip"),
      "/System/Applications/Notes.app"
    ),
  ].enumerated().map { index, app in
    SwitchItem(
      id: "ex\(index + 1)", pid: 0, title: app.1, appName: app.0,
      icon: NSWorkspace.shared.icon(forFile: app.2))
  }

  static let images: [String: NSImage] = {
    let examples: [NSImage?] = [render(finder), render(photos), render(notes)]
    return Dictionary(uniqueKeysWithValues: zip(items, examples).map { ($0.id, $1 ?? $0.icon) })
  }()

  private static func render(_ view: some View) -> NSImage? {
    let renderer = ImageRenderer(
      content: view.frame(width: 320, height: 208)
        .foregroundStyle(Color.black.opacity(0.86)).background(.white)
        .environment(\.colorScheme, .light))
    renderer.scale = 2
    return renderer.nsImage
  }

  private static var controls: some View {
    HStack(spacing: 4) {
      ForEach([Color.red, .orange, .green], id: \.self) { color in
        Image(systemName: "circle.fill").foregroundStyle(color)
      }
    }.font(.system(size: 8))
  }

  private static func toolbar(_ name: String, _ symbols: [String]) -> some View {
    HStack(spacing: 12) {
      controls
      Text(name).font(.system(size: 12, weight: .semibold))
      Spacer()
      ForEach(symbols, id: \.self) { Image(systemName: $0) }
    }.font(.system(size: 11, weight: .medium)).padding(.horizontal, 12).frame(height: 32)
  }

  private static var finder: some View {
    let directory = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/"
    let folder =
      NSImage(contentsOfFile: directory + "GenericFolderIcon.icns")
      ?? NSWorkspace.shared.icon(for: .folder)
    let names = [
      studioText("Дизайн", "Design"), studioText("Видео", "Video"), studioText("Музыка", "Music"),
      studioText("Макеты", "Layouts"),
      studioText("Графика", "Graphics"), studioText("Архив", "Archive"),
    ]
    let favorites = [
      ("clock", studioText("Недавние", "Recents")),
      ("rectangle.on.rectangle", studioText("Рабочий стол", "Desktop")),
      ("folder", studioText("Проекты", "Projects")),
      ("doc", studioText("Документы", "Documents")),
      ("arrow.down.circle", studioText("Загрузки", "Downloads")),
      ("cloud", "iCloud"),
    ]
    return VStack(spacing: 0) {
      toolbar(
        studioText("Проекты", "Projects"),
        ["square.grid.2x2", "square.and.arrow.up", "magnifyingglass"])
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 1) {
          ForEach(favorites.indices, id: \.self) { i in
            HStack(spacing: 5) {
              Image(systemName: favorites[i].0).frame(width: 12).foregroundStyle(.blue)
              Text(favorites[i].1).font(.system(size: 8.5))
            }.padding(.leading, 6).frame(width: 94, height: 23, alignment: .leading)
              .background(
                i == 2 ? Color.black.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7))
          }
        }.font(.system(size: 10)).frame(width: 104, height: 171, alignment: .top)
          .background(Color(white: 0.94), in: RoundedRectangle(cornerRadius: 10))
        Grid(horizontalSpacing: 9, verticalSpacing: 13) {
          ForEach(0..<2) { row in
            GridRow {
              ForEach(0..<3) { column in
                VStack(spacing: 1) {
                  Image(nsImage: folder).resizable().frame(width: 48, height: 48)
                  Text(names[row * 3 + column]).font(.system(size: 9))
                }.frame(width: 54)
              }
            }
          }
        }.frame(maxWidth: .infinity)
      }.padding([.leading, .bottom], 5)
    }
  }

  private static func landscape(_ name: String) -> Image {
    let directory = "/System/Library/Desktop Pictures/.thumbnails/"
    if let image = NSImage(contentsOfFile: directory + name + ".heic") {
      return Image(nsImage: image)
    }
    return Image(systemName: "photo")
  }

  private static var photos: some View {
    let strip = [
      "Big Sur Mountains", "Catalina Evening", "Tree Light", "Big Sur Road", "Big Sur Coastline",
      "Dome Light", "Big Sur Aerial", "Peak Light", "Catalina Light",
    ]
    return VStack(spacing: 0) {
      toolbar(studioText("Побережье", "Coast"), ["heart", "info.circle", "square.and.arrow.up"])
        .foregroundStyle(.white)
      landscape("Big Sur Coastline").resizable().scaledToFill().frame(width: 320, height: 146)
        .clipped()
      HStack(spacing: 3) {
        ForEach(strip, id: \.self) { name in
          landscape(name).resizable().scaledToFill().frame(width: 30, height: 19).clipped()
            .overlay {
              if name == "Big Sur Coastline" { Rectangle().strokeBorder(.white, lineWidth: 1.5) }
            }
        }
      }.frame(height: 30)
    }.background(Color(white: 0.09))
  }

  private static var notes: some View {
    VStack(spacing: 0) {
      toolbar(
        studioText("Заметки", "Notes"),
        ["sidebar.left", "square.and.pencil", "checklist", "square.and.arrow.up"])
      HStack(spacing: 0) {
        VStack(spacing: 2) {
          ForEach(
            [
              studioText("Путешествие", "Trip"), studioText("Билеты", "Tickets"),
              studioText("Встречи", "Meetings"),
              studioText("Идеи", "Ideas"),
            ], id: \.self
          ) { title in
            Text(title).font(.system(size: 10, weight: .semibold)).padding(.leading, 8)
              .frame(width: 96, height: 34, alignment: .leading)
              .background(
                title == studioText("Путешествие", "Trip") ? Color.yellow.opacity(0.63) : .clear,
                in: RoundedRectangle(cornerRadius: 8))
          }
        }.padding(4).frame(maxHeight: .infinity, alignment: .top)
          .background(Color(white: 0.96), in: RoundedRectangle(cornerRadius: 10))
        VStack(alignment: .leading, spacing: 7) {
          Text(studioText("Путешествие", "Trip")).font(.system(size: 18, weight: .bold))
          landscape("Big Sur Mountains").resizable().scaledToFill()
            .frame(width: 177, height: 66).clipShape(RoundedRectangle(cornerRadius: 5))
          Label {
            Text(studioText("Проложить маршрут", "Plan a route"))
          } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange)
          }
          Label(studioText("Собрать рюкзак", "Pack a bag"), systemImage: "circle")
        }.font(.system(size: 10)).labelStyle(.titleAndIcon).frame(
          maxWidth: .infinity, alignment: .center)
      }.padding([.leading, .bottom], 5)
    }
  }
}
