import Foundation
import Testing
@testable import ShannonCore

@Suite struct ContextReportTests {
    @Test func readsTheHeadlessTables() throws {
        let text = """
        ## Context Usage

        **Model:** claude-opus-5-5  
        **Tokens:** 15.9k / 1m (2%)

        ### Estimated usage by category

        | Category | Tokens | Percentage |
        |----------|--------|------------|
        | System prompt | 2.5k | 0.2% |
        | MCP tools | 664 | 0.1% |
        | MCP tools (deferred) | 7.9k | 0.8% |
        | Memory files | 81 | 0.0% |
        | Messages | 10 | 0.0% |
        | Free space | 951.1k | 95.1% |
        | Autocompact buffer | 33k | 3.3% |

        ### MCP Tools

        | Tool | Server | Tokens |
        |------|--------|--------|
        | mcp__blender__search_api_docs | blender | 633 |

        ### Memory Files

        | Type | Path | Tokens |
        |------|------|--------|
        | AutoMem | /x/memory/MEMORY.md | 81 |

        ### Skills

        | Skill | Source | Tokens |
        |-------|--------|--------|
        | dataviz | Built-in | ~480 |
        """
        let r = try #require(ContextReport.parse(text))
        #expect(r.used == 15_900 && r.window == 1_000_000)
        #expect(r.tokens("System prompt") == 2_500 && r.tokens("MCP tools") == 664)
        #expect(r.tokens("Autocompact buffer") == 33_000)
        #expect(r.fixedCategories.map(\.name) == ["System prompt", "MCP tools", "Memory files"])
        #expect(r.mcpTools == [.init(name: "mcp__blender__search_api_docs", detail: "blender", tokens: 633)])
        #expect(r.memoryFiles.first?.name == "/x/memory/MEMORY.md")
        #expect(r.skills.first?.tokens == 480 && r.skillCount == 1)
    }

    @Test func readsTheInteractiveLines() throws {
        let e = "\u{1B}"
        let text = """
        <local-command-stdout> \(e)[1mContext Usage\(e)[22m
        \(e)[38;2;130;125;189m⛁ ⛁ ⛁ \(e)[39m  \(e)[38;2;153;153;153m395.1k/1m tokens (40%)\(e)[39m
        \(e)[38;2;153;153;153m⛶ ⛶ ⛶ \(e)[39m  \(e)[38;2;136;136;136m⛁\(e)[39m System prompt: \(e)[38;2;153;153;153m4.4k tokens (0.4%)\(e)[39m
                  \(e)[38;2;130;125;189m⛁\(e)[39m Messages: \(e)[38;2;153;153;153m339.6k tokens (34.0%)\(e)[39m
                  \(e)[38;2;153;153;153m⛶\(e)[39m Free space: \(e)[38;2;153;153;153m571.9k (57.2%)\(e)[39m
                  \(e)[38;2;153;153;153m⛝ Autocompact buffer: 33k tokens (3.3%)\(e)[39m

        \(e)[1mAuto-compact window: \(e)[22m\(e)[38;2;153;153;153m1m tokens\(e)[39m

        \(e)[1mMCP tools\(e)[22m\(e)[38;2;153;153;153m · /mcp (loaded on-demand)\(e)[39m
        \(e)[38;2;153;153;153m└\(e)[39m \(e)[38;2;153;153;153m82 tools · 5.7k tokens\(e)[39m
        \(e)[1mSkills\(e)[22m\(e)[38;2;153;153;153m · /skills\(e)[39m
        \(e)[38;2;153;153;153m└\(e)[39m \(e)[38;2;153;153;153m90 skills · 9.9k tokens\(e)[39m
        \(e)[1mRead results using 317.5k tokens (32%)\(e)[22m
        </local-command-stdout>
        """
        let r = try #require(ContextReport.parse(text))
        #expect(r.used == 395_100 && r.window == 1_000_000)
        #expect(r.categories.map(\.name) == ["System prompt", "Messages", "Free space", "Autocompact buffer"])
        #expect(r.tokens("Messages") == 339_600)
        #expect(r.mcpToolCount == 82 && r.skillCount == 90 && r.memoryFileCount == nil)
        #expect(ClaudeUsage.window(inCommandOutput: text) == 1_000_000)
    }

    @Test func baseContextIsTheFirstReplyLessWhatYouSent() {
        var u = ClaudeUsage()
        let prompt = String(repeating: "a", count: 400)
        u.ingest(line: #"{"type":"user","message":{"role":"user","content":"\#(prompt)"}}"#)
        u.ingest(line: #"{"type":"assistant","message":{"id":"m1","usage":{"input_tokens":2,"cache_read_input_tokens":40000,"cache_creation_input_tokens":8100}}}"#)
        u.ingest(line: #"{"type":"user","message":{"role":"user","content":"more"}}"#)
        u.ingest(line: #"{"type":"assistant","message":{"id":"m2","usage":{"input_tokens":2,"cache_read_input_tokens":60000,"cache_creation_input_tokens":0}}}"#)
        #expect(u.baseContextTokens == 48_002)
        #expect(u.contextTokens == 60_002)
    }
}
