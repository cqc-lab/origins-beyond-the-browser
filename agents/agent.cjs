// LLM agent loop over the real Playwright MCP tools (tool schemas passed through unchanged, minus "$schema").
// API keys are read from local files by loadKeys() only; they are never printed or logged.
const fs = require('fs');
const Anthropic = require('@anthropic-ai/sdk').default || require('@anthropic-ai/sdk');
const OpenAI = require('openai').default || require('openai');

function loadKeys() {
  // The user stored each key in its own file; take the last whitespace-free token (tolerates an optional NAME= prefix).
  const rd = f => { const t = fs.readFileSync('D:/www876_rebuttal/' + f, 'utf8').trim(); return t.split(/[=\s]+/).filter(Boolean).pop(); };
  return { ANTHROPIC_API_KEY: rd('claude_api_key.txt'), OPENAI_API_KEY: rd('openai_api_key.txt') };
}
const SYSTEM = 'You are a browser automation agent. Use the provided browser tools to complete the user\'s task. ' +
  'Take a snapshot to see the page before interacting. When the task is complete, or if you cannot complete it, ' +
  'reply with a short final message and no tool call.';

function cleanSchema(s) { const c = JSON.parse(JSON.stringify(s || { type: 'object', properties: {} })); delete c.$schema; return c; }

async function runClaude(env, task, model, maxTurns, keys) {
  const client = new Anthropic({ apiKey: keys.ANTHROPIC_API_KEY, baseURL: 'https://api.anthropic.com' });
  const tools = env.tools.map(t => ({ name: t.name, description: t.description, input_schema: cleanSchema(t.inputSchema) }));
  const messages = [{ role: 'user', content: task }];
  const usage = { input: 0, output: 0 }; let final = null, served = null;
  for (let turn = 0; turn < maxTurns; turn++) {
    const r = await client.messages.create({ model, max_tokens: 4096, system: SYSTEM, tools, messages });
    served = r.model; usage.input += r.usage.input_tokens; usage.output += r.usage.output_tokens;
    messages.push({ role: 'assistant', content: r.content });
    const uses = r.content.filter(b => b.type === 'tool_use');
    if (!uses.length) { final = r.content.filter(b => b.type === 'text').map(b => b.text).join('\n'); break; }
    const results = [];
    for (const u of uses) {
      const res = await env.call(u.name, u.input || {});
      const text = (res.content || []).filter(x => x.type === 'text').map(x => x.text).join('\n') || '(no output)';
      results.push({ type: 'tool_result', tool_use_id: u.id, content: text, is_error: !!res.isError });
    }
    messages.push({ role: 'user', content: results });
  }
  return { final, usage, served, transcript: messages };
}

async function runOpenAI(env, task, model, maxTurns, keys) {
  const client = new OpenAI({ apiKey: keys.OPENAI_API_KEY, baseURL: 'https://api.openai.com/v1' });
  const tools = env.tools.map(t => ({ type: 'function', name: t.name, description: t.description,
    parameters: cleanSchema(t.inputSchema), strict: false }));
  const usage = { input: 0, output: 0 }; let final = null, served = null, prev = null;
  let input = [{ role: 'user', content: task }];
  const transcript = [{ role: 'user', content: task }];
  for (let turn = 0; turn < maxTurns; turn++) {
    const r = await client.responses.create({ model, instructions: SYSTEM, tools, input,
      ...(prev ? { previous_response_id: prev } : {}) });
    prev = r.id; served = r.model;
    if (r.usage) { usage.input += r.usage.input_tokens || 0; usage.output += r.usage.output_tokens || 0; }
    transcript.push({ role: 'assistant', output: r.output });
    const calls = (r.output || []).filter(o => o.type === 'function_call');
    if (!calls.length) { final = r.output_text || ''; break; }
    input = [];
    for (const c of calls) {
      let args = {}; try { args = JSON.parse(c.arguments || '{}'); } catch {}
      const res = await env.call(c.name, args);
      const text = (res.content || []).filter(x => x.type === 'text').map(x => x.text).join('\n') || '(no output)';
      input.push({ type: 'function_call_output', call_id: c.call_id, output: text });
    }
    transcript.push({ role: 'tool', outputs: input });
  }
  return { final, usage, served, transcript };
}

module.exports = { loadKeys, runClaude, runOpenAI, SYSTEM };
