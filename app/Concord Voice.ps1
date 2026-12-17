function Invoke-RoomRecorder([string] $Command) {
    if (!('ConcordRecorder' -as [type])) {
        Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
using System.Text;

public static class ConcordRecorder {
    [DllImport("winmm.dll", CharSet = CharSet.Unicode)]
    public static extern int mciSendString(string command, StringBuilder result, int length, System.IntPtr callback);

    [DllImport("winmm.dll", CharSet = CharSet.Unicode)]
    public static extern bool mciGetErrorString(int code, StringBuilder result, int length);
}
'@
    }
    $code = [ConcordRecorder]::mciSendString($Command, $null, 0, [IntPtr]::Zero)
    if ($code -ne 0) {
        $description = [Text.StringBuilder]::new(256)
        [void] [ConcordRecorder]::mciGetErrorString($code, $description, $description.Capacity)
        throw $description.ToString()
    }
}

function Close-RoomMicrophone {
    try { Invoke-RoomRecorder 'close concordvoice' } catch {}
    $state.Recording = $null
}

function Complete-RoomRecording {
    if (!$state.Recording) { return }
    $path = Join-Path $directory ("voice-" + [Guid]::NewGuid().ToString('N') + '.wav')
    try {
        Invoke-RoomRecorder 'stop concordvoice wait'
        Invoke-RoomRecorder ('save concordvoice "' + $path + '" wait')
        $state.AttachmentJob = Start-RoomCall @{ action = 'transcribe'; directory = $directory; recording = $path }
        $state.AttachmentJob.VoicePath = $path
    } catch {
        [IO.File]::Delete($path)
        $state.Notice = (Get-BridgeText 'Não foi possível preparar a gravação. {0}' @(($_.Exception.Message)))
    } finally { Close-RoomMicrophone; Show-Status }
}

function Stop-RoomSpeech {
    if ($state.Speech) {
        # Async, purge the queue and treat the argument as plain text.
        try { [void] $state.Speech.Speak('', 19) }
        catch {
            $state.Speech = $null
            $state.SpeechVoices.Clear()
        }
    }
}

function Read-RoomReply([string] $Role, [string] $Content) {
    if (!$ReadReplies.IsChecked) { return }
    try {
        if (!$state.Speech) { $state.Speech = New-Object -ComObject SAPI.SpVoice }
        if (!$state.SpeechVoices.ContainsKey($Role)) {
            $name = if ($Role -eq 'claude') { 'Maria' } else { 'Daniel' }
            try {
                $token = New-Object -ComObject SAPI.SpObjectToken
                $token.SetId("HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech_OneCore\Voices\Tokens\MSTTS_V110_ptBR_${name}M")
                $state.Speech.Voice = $token
            } catch {
                $portuguese = $state.Speech.GetVoices('Language=416')
                $state.Speech.Voice = if ($portuguese.Count) { $portuguese.Item(0) } else { $state.Speech.GetVoices().Item(0) }
            }
            $state.SpeechVoices[$Role] = $state.Speech.Voice
        } else { $state.Speech.Voice = $state.SpeechVoices[$Role] }
        $label = switch ($Role) { claude { 'Claude' } gemini { 'Gemini' } qwen { 'Qwen Code' } deepseek { 'DeepSeek' } default { 'Codex' } }
        [void] $state.Speech.Speak("$label. $Content", 17)
    } catch {
        $ReadReplies.IsChecked = $false
        $ReadReplies.ToolTip = (Get-BridgeText 'Não foi possível ler a resposta em voz alta. {0}' @(($_.Exception.Message)))
    }
}

$VoiceInput.Add_Click({
    if (!$VoiceInput.IsEnabled) { return }
    if ($state.Recording) { Complete-RoomRecording; return }
    $state.Notice = ''
    try {
        Stop-RoomSpeech
        Invoke-RoomRecorder 'open new type waveaudio alias concordvoice'
        Invoke-RoomRecorder 'record concordvoice'
        $state.Recording = [Diagnostics.Stopwatch]::StartNew()
    } catch {
        Close-RoomMicrophone
        $state.Notice = (Get-BridgeText 'Não foi possível abrir o microfone. Confira o acesso no Windows. {0}' @(($_.Exception.Message)))
    }
    Show-Status
})
$ReadReplies.Add_Unchecked({ Stop-RoomSpeech })
$window.Add_PreviewKeyDown({
    if ($_.Key -eq 'Escape' -and $state.Recording) {
        Close-RoomMicrophone
        $state.Notice = (Get-BridgeText 'Gravação descartada.')
        $_.Handled = $true
        Show-Status
    }
})
