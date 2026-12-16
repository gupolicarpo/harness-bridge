# Harness Bridge

Uma sala local para conversar com Codex, Claude Code e Gemini sobre a mesma pasta. Escolha os participantes de cada envio e os modelos com seus níveis de esforço. A sala pode encaminhar réplicas para que os agentes comentem as respostas dos colegas.

O app inicia os clientes oficiais instalados no Windows em segundo plano quando você envia uma mensagem. Basta entrar na sua conta em cada cliente uma vez. A conversa usa os limites das suas contas, sem exigir chaves de API. Quando a opção **Do próprio harness** está selecionada, o Codex e o Claude Code aplicam suas configurações e a sala mostra os pedidos de aprovação que eles encaminham. O Gemini participa pelo Antigravity CLI, com uso de créditos extras desativado e acesso de consulta à pasta do projeto.

## Instalação no Windows

1. Instale o Node.js 22.12 ou mais recente.
2. Instale o [Codex CLI](https://developers.openai.com/codex/cli) via npm e o [Claude Code](https://code.claude.com/docs/en/setup) com o instalador nativo. Abra ambos e entre nas suas contas. Os comandos `codex.cmd` e `claude.exe` precisam estar no PATH.
3. Para usar o Gemini, instale o [Antigravity CLI](https://antigravity.google/docs/cli/install/), confirme que `agy.exe` está no PATH e entre no CLI com sua conta Google.
4. Na pasta deste repositório, rode `npm ci --ignore-scripts`. O SQLite usado pelo Concord já vem compilado para Windows.
5. Abra **Abrir Harness Bridge.cmd**. Na primeira abertura, ele compila o launcher com o .NET Framework do Windows. Depois, você também pode abrir **app/Harness Bridge.exe**.

## Áudio e anexos

Para processar anexos e transcrever o microfone, instale Python 3.13, deixe `python.exe` no PATH e rode:

```powershell
python -m pip install -r requirements-media.txt
python -c "from faster_whisper import WhisperModel; WhisperModel('base', device='cpu', compute_type='int8')"
```

O segundo comando baixa o modelo uma vez. Depois disso, a transcrição é local. **Ler respostas** usa as vozes instaladas no Windows e pode ser usado sem Python.

## Dados locais e integração com Concord

O histórico da sala, as preferências e os anexos ficam em `%LOCALAPPDATA%\HarnessBridge`. As sessões nativas ficam sob controle de cada harness.

Na lateral **Sessões**, expanda **Codex** ou **Claude Code** para consultar até 100 conversas locais recentes por harness. Uma conversa aberta mostra até 160 mensagens de texto recentes e se atualiza automaticamente a cada poucos segundos. Use **Atualizar histórico** para conferir na hora. Para continuar a mesma conversa, escreva uma mensagem e use a seta ou Ctrl+Enter. O Bridge encaminha só a mensagem nova ao harness daquela sessão.

As **Salas do Bridge** têm seu próprio grupo. A busca filtra por nome ou pasta, e o menu do botão direito permite fixar conversas. O ponto amarelo indica uma conversa não lida. Ele muda para azul quando o histórico é exibido.

A sala é do Harness Bridge. A aba **Recursos do projeto** usa o [Concord MCP](https://github.com/Get-Concord-AI/concord-mcp) para tarefas, mensagens e estado compartilhado. Para usar essa aba, instale o Git, selecione uma pasta que seja um repositório Git e clique em **Preparar pasta**.

O Harness Bridge usa a licença [MIT](LICENSE). O Concord MCP é um projeto independente da Concord AI, também sob MIT. Seu aviso está em [LICENSE-CONCORD](LICENSE-CONCORD). Os avisos das fontes estão em [app/Fonts](app/Fonts).
