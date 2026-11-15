import XCTest
@testable import TaskFlow

/// LOCK-clawhub-skills-20261115. Каталог навыков ClawHub: разбор ответов
/// сервера и признак «уже установлен». Поиск и установка живут на сервере —
/// здесь проверяется только то, что клиент обязан показать правильно.
final class ClawhubSkillTests: XCTestCase {

    func testCatalogDecodesFromServerResponse() throws {
        let json = #"{"items":[{"ref":"pskoett/self-improving-agent","slug":"self-improving-agent","owner":"pskoett","name":"Self Improving Agent","summary":"learns from mistakes","downloads":492992,"stars":4020,"url":"https://clawhub.ai/pskoett/skills/self-improving-agent"}],"query":"","sort":"downloads"}"#
        let catalog = try JSONDecoder().decode(ClawhubCatalog.self, from: Data(json.utf8))
        XCTAssertEqual(catalog.items.count, 1)
        let item = try XCTUnwrap(catalog.items.first)
        XCTAssertEqual(item.id, "pskoett/self-improving-agent")
        XCTAssertEqual(item.owner, "pskoett")
        XCTAssertEqual(item.downloads, 492992)
        XCTAssertEqual(item.downloadsText, "492 992 загрузок")
    }

    func testZeroDownloadsHasNoSubtitle() {
        let item = ClawhubSkill(ref: "a/b", slug: "b", owner: "a", name: "B", summary: "",
                                downloads: 0, stars: 0, url: "https://clawhub.ai/a/skills/b")
        XCTAssertNil(item.downloadsText)
    }

    func testInstallResultText() throws {
        let json = #"{"ok":true,"role":"secretary","name":"self-improving-agent","ref":"pskoett/self-improving-agent","path":"/home/maksim/taskflow/roles/secretary/skills/self-improving-agent","files":17}"#
        let result = try JSONDecoder().decode(ClawhubInstallResult.self, from: Data(json.utf8))
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.summaryText, "self-improving-agent установлен роли secretary, файлов: 17")
    }

    func testSkillCardKeepsMarkdownAndCanonicalUrl() throws {
        let json = #"{"item":null,"skillMd":"---\nname: x\n---\n","canonicalUrl":"https://clawhub.ai/pskoett/skills/self-improving-agent"}"#
        let card = try JSONDecoder().decode(ClawhubSkillCard.self, from: Data(json.utf8))
        XCTAssertTrue(card.skillMd.contains("name: x"))
        XCTAssertEqual(card.canonicalUrl, "https://clawhub.ai/pskoett/skills/self-improving-agent")
    }

    func testInstalledCheckMatchesFolderName() {
        let item = ClawhubSkill(ref: "pskoett/self-improving-agent", slug: "self-improving-agent",
                                owner: "pskoett", name: "SIA", summary: "", downloads: 0, stars: 0,
                                url: "https://clawhub.ai/pskoett/skills/self-improving-agent")
        let installed = [InstalledRoleSkill(name: "self-improving-agent", description: "…"),
                         InstalledRoleSkill(name: "brief", description: nil)]
        XCTAssertTrue(item.isInstalled(in: installed))
        let other = ClawhubSkill(ref: "a/b", slug: "other", owner: "a", name: "O", summary: "",
                                 downloads: 0, stars: 0, url: "")
        XCTAssertFalse(other.isInstalled(in: installed))
    }
}
