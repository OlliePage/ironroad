extension ActivityType {
    /// The exercise that is drawn doing this, by its template. The rest have no picture yet.
    public var pictureTemplateID: String? {
        switch self {
        case .running: "243710DE"
        case .walking, .hiking: "33EDD7DB"
        case .swimming: "B60A678F"
        case .rowing: "0222DB42"
        default: nil
        }
    }
}
