/// The kinds of device a player signs in on. One of each can be signed in at a
/// time: an iPad does not sign the iPhone out, while a new iPhone still shuts
/// out a lost one. A Watch can also go without one, on its iPhone's connection.
///
/// The words are sent by the app and kept by the database, so none may ever be
/// changed.
public enum SignInDevice: String, Codable, Sendable, CaseIterable {
    case iPhone = "iphone"
    case iPad = "ipad"
    case watch
}
