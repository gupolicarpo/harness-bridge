import { spawn } from 'node-pty';

export async function runNativeTerminal(executable, args, { cwd, env }, size, input) {
  function dimensions({ cols, rows }) {
    if (!Number.isInteger(cols) || cols < 2 || cols > 500 || !Number.isInteger(rows) || rows < 2 || rows > 300) {
      throw new Error('Invalid terminal size.');
    }
    return { cols, rows };
  }
  const terminal = spawn(executable, args, { cwd, env: { ...env, TERM: 'xterm-256color' },
    name: 'xterm-256color', ...dimensions(size) });
  const closed = new Promise(resolve => terminal.onExit(({ exitCode }) => resolve({ exitCode })));
  terminal.onData(data => process.stdout.write(JSON.stringify({ kind: 'terminal', data }) + '\n'));
  async function receive() {
    try {
      for await (const line of input) {
        const frame = JSON.parse(line);
        if (frame.kind === 'input' && typeof frame.data === 'string') terminal.write(frame.data);
        if (frame.kind === 'size') {
          const { cols, rows } = dimensions(frame);
          terminal.resize(cols, rows);
        }
      }
    } finally {
      terminal.kill();
    }
  }
  return Promise.race([closed, receive().then(() => closed)]);
}
