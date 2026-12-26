import Foundation

/// Общее для приложения и записи экрана. Кадры идут через 127.0.0.1, а не через App Group:
/// при установке через Sideloadly группы переименовываются или пропадают.
enum Link {
    static let port: UInt16 = 47811
    /// Высота верхней полосы экрана в долях ширины: там ник, клан и таймер. Остальное не передаём.
    static let stripRatio: Double = 0.40
    static let maxFrame = 3_000_000
}
