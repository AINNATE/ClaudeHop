import ClaudeHopCLI
import Foundation

// Điểm vào của CLI `claudehop` (Linux, Windows; trên macOS là `claudehop-cli`). Logic nằm trong ClaudeHopCLI.
let status = await CLI(app: makePlatformClaudeApp()).run(Array(CommandLine.arguments.dropFirst()))
exit(status)
