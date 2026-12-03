import Testing

@testable import PDFMCPCore

/// The allow-lists arrive as command-line arguments, so a parse that quietly went wrong is
/// a scope that quietly went wrong.
@Suite("Configuration")
struct ConfigurationTests {

    @Test("Each flag takes the bare arguments after it, up to the next flag")
    func flagsTakeTheirValues() {
        let configuration = Configuration.parse([
            "--read-roots", "/Users/user/Documents", "/Users/user/Downloads",
            "--write-roots", "/Users/user/Output",
        ])
        #expect(configuration.readRoots == ["/Users/user/Documents", "/Users/user/Downloads"])
        #expect(configuration.writeRoots == ["/Users/user/Output"])
    }

    /// Claude Desktop passes an unset setting through as its literal placeholder.
    @Test("An unsubstituted placeholder or a blank value configures nothing")
    func placeholdersAreDropped() {
        let configuration = Configuration.parse([
            "--read-roots", "${user_config.read_roots}", "  ",
            "--write-roots", " ${user_config.write_roots} ",
        ])
        #expect(configuration.readRoots == [])
        #expect(configuration.writeRoots == [])
    }

    @Test("An unknown flag is skipped and does not end up in a list")
    func unknownFlagsAreIgnored() {
        let configuration = Configuration.parse([
            "--verbose", "--read-roots", "/Users/user/Documents", "--colour", "blue",
        ])
        #expect(configuration.readRoots == ["/Users/user/Documents"])
        #expect(configuration.writeRoots == [])
    }

    @Test("No arguments at all means nothing is reachable")
    func nothingByDefault() {
        #expect(Configuration.parse([]) == Configuration())
        #expect(Configuration().readRoots.isEmpty && Configuration().writeRoots.isEmpty)
    }
}
