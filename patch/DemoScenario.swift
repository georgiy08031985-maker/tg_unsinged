import Foundation
import Postbox
import MtProtoKit

// Offline demo mode: one local account, one local chat, no network.
public let demoOfflineMode: Bool = true

public let demoAccountPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(777000001))
public let demoChatPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(777000002))

/// A connection that never opens, so nothing leaves the device.
final class DemoOfflineConnectionInterface: NSObject, MTTcpConnectionInterface {
    func setGetLogPrefix(_ getLogPrefix: (() -> String)?) {
    }
    
    func setUsageCalculationInfo(_ usageCalculationInfo: MTNetworkUsageCalculationInfo?) {
    }
    
    func connect(toHost inHost: String, onPort port: UInt16, viaInterface inInterface: String?, withTimeout timeout: TimeInterval, error errPtr: NSErrorPointer) -> Bool {
        return true
    }
    
    func write(_ data: Data) {
    }
    
    func readData(toLength length: UInt, withTimeout timeout: TimeInterval, tag: Int) {
    }
    
    func disconnect() {
    }
    
    func resetDelegate() {
    }
}

private func demoUser(id: PeerId, name: String, username: String?, isBot: Bool) -> TelegramUser {
    return TelegramUser(
        id: id,
        accessHash: .personal(1),
        firstName: name,
        lastName: nil,
        username: username,
        phone: nil,
        photo: [],
        botInfo: isBot ? BotUserInfo(flags: [], inlinePlaceholder: nil) : nil,
        restrictionInfo: nil,
        flags: [],
        emojiStatus: nil,
        usernames: [],
        storiesHidden: nil,
        nameColor: nil,
        backgroundEmojiId: nil,
        profileColor: nil,
        profileBackgroundEmojiId: nil,
        subscriberCount: nil,
        verificationIconFileId: nil
    )
}

func demoSeed(transaction: Transaction) -> AuthorizedAccountState {
    let now = Int32(Date().timeIntervalSince1970)
    let users: [Peer] = [
        demoUser(id: demoAccountPeerId, name: "Demo", username: nil, isBot: false),
        demoUser(id: demoChatPeerId, name: "Demo Bot", username: "demo_bot", isBot: true)
    ]
    transaction.updatePeersInternal(users, update: { _, updated in
        return updated
    })
    
    let button = ReplyMarkupButton(title: "Открыть", titleWhenForwarded: nil, action: .callback(requiresPassword: false, data: MemoryBuffer()), style: nil)
    let keyboard = ReplyMarkupMessageAttribute(rows: [ReplyMarkupRow(buttons: [button])], flags: [.inline], placeholder: nil)
    
    let lines: [(incoming: Bool, text: String, attributes: [MessageAttribute])] = [
        (false, "/start", []),
        (true, "Привет! Это проверка чата без сети 👋", []),
        (false, "Вижу тебя", []),
        (true, "Отлично. Ниже должна быть кнопка.", [keyboard])
    ]
    var messages: [StoreMessage] = []
    for (index, line) in lines.enumerated() {
        messages.append(StoreMessage(
            id: MessageId(peerId: demoChatPeerId, namespace: Namespaces.Message.Cloud, id: Int32(index + 1)),
            customStableId: nil,
            globallyUniqueId: nil,
            groupingKey: nil,
            threadId: nil,
            timestamp: now - Int32(lines.count - index) * 20,
            flags: line.incoming ? [.Incoming] : [],
            tags: [],
            globalTags: [],
            localTags: [],
            forwardInfo: nil,
            authorId: line.incoming ? demoChatPeerId : demoAccountPeerId,
            text: line.text,
            attributes: line.attributes,
            media: []
        ))
    }
    let _ = transaction.addMessages(messages, location: .UpperHistoryBlock)
    
    let lastId = Int32(lines.count)
    transaction.resetIncomingReadStates([demoChatPeerId: [Namespaces.Message.Cloud: .idBased(maxIncomingReadId: lastId, maxOutgoingReadId: lastId, maxKnownId: lastId, count: 0, markedUnread: false)]])
    transaction.updatePeerChatListInclusion(demoChatPeerId, inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil))
    
    let state = AuthorizedAccountState(isTestingEnvironment: false, masterDatacenterId: 2, peerId: demoAccountPeerId, state: AuthorizedAccountState.State(pts: 1, qts: 0, date: now, seq: 1), invalidatedChannels: [])
    transaction.setState(state)
    return state
}
