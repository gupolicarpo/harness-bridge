# Harness Bridge

Uma sala local para conversar com o Codex e o Claude Code e trabalhar com os dois na mesma pasta. Escolha um ou dois participantes, o modelo e o nível de esforço de cada um. A sala pode encaminhar réplicas para que os agentes comentem o trabalho um do outro.

O app usa o Codex CLI e o Claude Code instalados no Windows com as contas já conectadas. A conversa usa os limites das suas assinaturas, sem exigir chaves de API. Quando a opção **Do próprio harness** está selecionada, os harnesses aplicam suas configurações e a sala mostra os pedidos de aprovação que eles encaminham.

## Instalação no Windows

1. Instale o Node.js 22.12 ou mais recente.
2. Instale o [Codex CLI](https://developers.openai.com/codex/cli) via npm e o [Claude Code](https://code.claude.com/docs/en/setup) com o instalador nativo. Abra ambos e entre nas suas contas. Os comandos `codex.cmd` e `claude.exe` precisam estar no PATH.
3. Na pasta deste repositório, rode `npm ci --ignore-scripts`. O SQLite usado pelo Concord já vem compilado para Windows.
4. Abra **Abrir Harness Bridge.cmd**. Na primeira abertura, ele compila o launcher com o .NET Framework do Windows. Depois, você também pode abrir **app/Harness Bridge.exe**.

## Áudio e anexos

Para processar anexos e transcrever o microfone, instale Python 3.13, deixe `python.exe` no PATH e rode:

```powershell
python -m pip install -r requirements-media.txt
python -c "from faster_whisper import WhisperModel; WhisperModel('base', device='cpu', compute_type='int8')"
```

O segundo comando baixa o modelo uma vez. Depois disso, a transcrição é local. **Ler respostas** usa as vozes instaladas no Windows e pode ser usado sem Python.

## Dados locais e integração com Concord

O histórico da sala, as preferências e os anexos ficam em `%LOCALAPPDATA%\HarnessBridge`. As sessões nativas ficam sob controle de cada harness.

A sala é do Harness Bridge. A aba **Recursos do projeto** usa o [Concord MCP](https://github.com/Get-Concord-AI/concord-mcp) para tarefas, mensagens e estado compartilhado. Para usar essa aba, instale o Git, selecione uma pasta que seja um repositório Git e clique em **Preparar pasta**.

O Harness Bridge usa a licença [MIT](LICENSE). O Concord MCP é um projeto independente da Concord AI, também sob MIT. Seu aviso está em [LICENSE-CONCORD](LICENSE-CONCORD). Os avisos das fontes estão em [app/Fonts](app/Fonts).
