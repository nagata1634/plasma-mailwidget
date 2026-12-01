import QtQuick
import QtTest
import "../package/contents/ui"
Item {
    id: top_; width: 400; height: 420
    property var sent: []
    property int reply: 200
    property string body: '{"url":"https://example.invalid/"}'
    GoogleSetup {
        id: s; anchors.fill: parent; service: "tasks"; status: ({ state: "missing", setup: { state: "idle", error: "" } })
        request: (m, p, b, done) => { top_.sent.push([m, p, b]); if (done) done({ status: top_.reply, responseText: top_.body }) }
    }
    TestCase {
        name: "Setup"; when: windowShown
        function find(item, test) { for (const c of item.children) { if (test(c)) return c; const f = find(c, test); if (f) return f } return null }
        function field(n) { return find(s, c => c.placeholderText !== undefined && c.echoMode === n) }
        function test_enter() {
            const id = field(TextInput.Normal), sec = field(TextInput.Password); verify(id && sec)
            const b = find(s, c => c.text !== undefined && c.clicked !== undefined && c.visible && c.enabled !== undefined && c.down !== undefined && c.Accessible); verify(b)
            id.text = " abc "; sec.text = "topsecret"; wait(50); s.start()
            compare(top_.sent.length, 1); compare(top_.sent[0][1], "/google/setup"); compare(top_.sent[0][2].client_id, "abc"); compare(top_.sent[0][2].client_secret, "topsecret")
            compare(sec.text, "topsecret"); verify(s.problem !== "")               // Google 以外の行き先は開かず、欄も消さない
            top_.body = '{"url":"https://accounts.google.com/o/oauth2/v2/auth?x=1"}'; s.start(); compare(sec.text, ""); compare(s.problem, "")
            top_.reply = 400; top_.body = '{"error":"bad_id"}'; sec.text = "x"; s.start(); verify(s.problem !== "")
            s.status = { state: "missing", setup: { state: "waiting", error: "" } }; wait(50); verify(!id.visible)
            s.status = { state: "locked", setup: { state: "idle", error: "" } }; wait(50); verify(!field(TextInput.Password).visible)   // 閉じているだけなら入力欄を出さない
        }
    }
}
