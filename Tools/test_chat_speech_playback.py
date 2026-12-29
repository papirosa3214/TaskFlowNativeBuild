#!/usr/bin/env python3
"""Exercise production cloud playback lifecycle with controlled network/audio boundaries."""
from pathlib import Path
import subprocess, tempfile
root=Path(__file__).resolve().parents[1]
source=(root/'Sources/Chat/Shared/ChatMessageSpeaker.swift').read_text()
audio_lifetime=(root/'Sources/Core/Speech/SecretaryVoiceAudioLifetime.swift').read_text()
def method(marker):
    start=source.index(marker);opening=source.index('{',start);end=opening+1;depth=1
    while depth:
        depth+=(source[end]=='{')-(source[end]=='}');end+=1
    return source[start:end].replace('fileprivate func','func').replace('private func','func')
methods='\n'.join(method(x) for x in ['private func readCloud(', 'func play(', 'func stop(', 'fileprivate func finish('])
delegates = source[source.index('extension ChatMessageSpeaker: AVSpeechSynthesizerDelegate'):source.index('/// Текст ответа')]
delegates += source[source.index('extension ChatMessageSpeaker: AVAudioPlayerDelegate'):]
delegates = delegates.replace('extension ChatMessageSpeaker: AVSpeechSynthesizerDelegate', 'extension Speaker').replace('extension ChatMessageSpeaker: AVAudioPlayerDelegate', 'extension Speaker')
harness=r'''
import Foundation
__AUDIO_LIFETIME__
final class AVSpeechUtterance {}
typealias AVSpeechSynthesizer = Synth
final class Synth {
    var isSpeaking=false;var isPaused=false
    enum Boundary { case immediate }
    func stopSpeaking(at: Boundary) {}
}
final class AVAudioSession {
    static let session=AVAudioSession()
    var active=false
    static func sharedInstance()->AVAudioSession {session}
    enum Category {case playback};enum Mode {case spokenAudio}
    struct Options: OptionSet {let rawValue:Int;static let duckOthers=Self(rawValue:1);static let notifyOthersOnDeactivation=Self(rawValue:2)}
    func setCategory(_ c: Category, mode:Mode, options:Options)throws{}
    func setActive(_ a:Bool,options:Options=[])throws{active=a}
}
final class AVAudioPlayer {
    static var plays=0;static var succeeds=true;static var throwOnInit=false
    weak var delegate: AnyObject?
    init(data:Data)throws{if Self.throwOnInit {throw NSError(domain:"decode",code:1)}}
    func play()->Bool {Self.plays+=1;return Self.succeeds}
    func stop(){}
}
enum ChatSpeechText { static func prepare(_ s:String)->String{s} }
@MainActor final class API {
    var pending:[CheckedContinuation<Data,Error>]=[]
    func speechAudio(text:String,provider:String,voice:String?)async throws->Data {
        try await withCheckedThrowingContinuation {pending.append($0)}
    }
}
@MainActor final class Speaker {
    static let cloudVoiceKey="test.speech.voice"
    let api=API();let synthesizer=Synth()
    var audioPlayer:AVAudioPlayer?
    var speakingID:String?
    var errorText:String?
    var isLoading=false
    var cloudTask:Task<Void,Never>?
    var playbackGeneration=0
    var audioSessionActive=false
    var currentUtteranceID:ObjectIdentifier?
    __METHODS__
}
__DELEGATES__
@main struct Tests {
    @MainActor static func main()async {
        var failed=0
        func check(_ n:String,_ ok:Bool){print("\(ok ? "PASS":"FAIL") \(n)");if !ok{failed+=1}}
        func settle()async {for _ in 0..<20{await Task.yield()}}
        let stopped=Speaker()
        stopped.readCloud(id:"old",text:"A",provider:"gemini")
        await settle();stopped.stop()
        stopped.api.pending[0].resume(returning:Data([1]))
        await settle()
        check("stopped request cannot start audio later",stopped.speakingID==nil && AVAudioPlayer.plays==0)
        let newer=Speaker()
        newer.readCloud(id:"A",text:"A",provider:"gemini");await settle()
        newer.readCloud(id:"B",text:"B",provider:"gemini");await settle()
        newer.api.pending[0].resume(throwing:NSError(domain:"old",code:1));await settle()
        check("old request error cannot clear newer reading",newer.speakingID=="B")
        newer.api.pending[1].resume(throwing:NSError(domain:"cloud",code:502));await settle()
        check("current cloud error becomes visible",newer.errorText != nil && newer.speakingID==nil)
        let player=Speaker();AVAudioPlayer.succeeds=false
        player.play(data:Data([1]),id:"preview")
        check("audio start failure becomes visible",player.errorText != nil && player.speakingID==nil)
        AVAudioPlayer.throwOnInit=true
        let decode=Speaker();decode.play(data:Data([0]),id:"broken")
        check("decode failure releases activated audio session",!AVAudioSession.session.active)
        AVAudioPlayer.throwOnInit=false
        let callbacks=Speaker()
        let oldUtterance=AVSpeechUtterance();let nextUtterance=AVSpeechUtterance()
        callbacks.currentUtteranceID=ObjectIdentifier(nextUtterance)
        callbacks.speakingID="new";callbacks.isLoading=true
        callbacks.speechSynthesizer(callbacks.synthesizer,didCancel:oldUtterance)
        await settle()
        check("old synth callback cannot clear new reading",callbacks.speakingID=="new" && callbacks.isLoading)
        let oldPlayer=try! AVAudioPlayer(data:Data([1]));let nextPlayer=try! AVAudioPlayer(data:Data([1]))
        callbacks.audioPlayer=nextPlayer;callbacks.speakingID="next-audio"
        callbacks.audioPlayerDidFinishPlaying(oldPlayer,successfully:true)
        await settle()
        check("old audio callback cannot clear new player",callbacks.audioPlayer === nextPlayer && callbacks.speakingID=="next-audio")
        callbacks.errorText="old error";callbacks.stop()
        check("explicit stop clears prior error",callbacks.errorText==nil)
        let owner=UUID()
        try! SecretaryVoiceAudioLifetime.shared.begin(owner, prepare: {}, acquire: { {} })
        let blocked=Speaker();AVAudioSession.session.active=true
        let priorPlays=AVAudioPlayer.plays
        blocked.readCloud(id:"during-call",text:"A",provider:"gemini")
        await settle()
        blocked.play(data:Data([1]),id:"during-call")
        check("active call blocks competing playback and preserves AVAudioSession",blocked.api.pending.isEmpty && blocked.errorText != nil && AVAudioPlayer.plays==priorPlays && AVAudioSession.session.active)
        SecretaryVoiceAudioLifetime.shared.end(owner)
        AVAudioSession.session.active=false
        AVAudioPlayer.succeeds=true
        blocked.play(data:Data([1]),id:"after-call")
        check("playback is available after the call ends",blocked.speakingID=="after-call" && AVAudioPlayer.plays==priorPlays+1)
        blocked.stop()
        exit(failed==0 ? 0:1)
    }
}
'''.replace('__AUDIO_LIFETIME__',audio_lifetime).replace('__METHODS__',methods).replace('__DELEGATES__',delegates)
with tempfile.TemporaryDirectory(prefix='tf-speech-lifecycle-') as tmp:
    tmp=Path(tmp);main=tmp/'main.swift';main.write_text(harness);exe=tmp/'run'
    subprocess.run(['swiftc','-j','1','-parse-as-library',str(main),'-o',str(exe)],check=True,timeout=30)
    subprocess.run([str(exe)],check=True,timeout=30)
