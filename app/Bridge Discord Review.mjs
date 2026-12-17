import { pathToFileURL } from 'node:url';
import { withComposioConnect } from './Bridge Composio Connect.mjs';

const channelId = /^\d{17,20}$/;

export function reviewDiscordMessages(messages, channel) {
  if (!Array.isArray(messages)) throw new Error('Discord did not return a message list.');
  const relevant = messages.filter(message => !message.author?.bot && message.channel_id === channel);
  const flags = [];
  const repeated = new Map();
  for (const message of relevant) {
    if (!channelId.test(message.id)) continue;
    const text = message.content?.trim().toLowerCase().replace(/\s+/g, ' ');
    if (text?.length >= 16 && message.author?.id) {
      const key = message.author.id + ':' + text;
      if (!repeated.has(key)) repeated.set(key, []);
      repeated.get(key).push(message.id);
    }
    const mentions = (message.mentions?.length ?? 0) + (message.mention_roles?.length ?? 0);
    if (mentions >= 5 || message.mention_everyone) flags.push({ kind: 'mentions', id: message.id });
  }
  for (const group of repeated.values()) {
    if (group.length >= 3) flags.push({ kind: 'repetition', id: group[0], count: group.length });
  }
  return {
    reviewed: relevant.length,
    textAvailable: relevant.some(message => Boolean(message.content?.trim())),
    flags,
  };
}

function normalizedName(name = '') {
  return name.normalize('NFKD').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '');
}

function requestedChannel(question = '') {
  return question.match(/<#(\d{17,20})>/)?.[1]
    ?? question.match(/https:\/\/(?:www\.)?discord\.com\/channels\/\d{17,20}\/(\d{17,20})/)?.[1]
    ?? question.match(/(?:^|\s)#([\w-]+)/)?.[1]
    ?? question.match(/(?:^|(?:\b(?:o|a|no|na|do|da|the|in|on))\s+)(?:canal|channel)\s+([\w-]+)/i)?.[1]
    ?? question.match(/\b(?:no|na|in|on)(?:\s+the)?\s+([\w-]+)\s+(?:canal|channel)\b/i)?.[1];
}

function parseTargets(question, context) {
  const correction = question.match(/^(.+?)\s+(?:(?:é\s+)?o\s+nome\s+do\s+usu[aá]rio|is\s+the\s+user(?:name)?)\s*[.!]?$/i)?.[1];
  const author = correction
    ?? question.match(/<@!?(\d{17,20})>/)?.[1]
    ?? question.match(/(?:\busu[aá]rio\b|\buser\b|\busername\b|\bauthor\b|\bautor\b)\s*(?:[:=]\s*)?["“']([^"”']+)["”']/i)?.[1]
    ?? question.match(/(?:\busu[aá]rio\b|\buser\b|\busername\b|\bauthor\b|\bautor\b)\s*(?:[:=]\s*)?@?([\p{L}\p{N}._-]+(?:[ \t]+\d+)?)/iu)?.[1]
    ?? question.match(/(?:^|\s)@([\w.-]+)/)?.[1];
  const retry = /\b(?:de novo|novamente|outra vez|repita a busca|again|retry)\b/i.test(question);
  const sameChannel = /\b(?:n?ess[ea]|n?est[ea]|n?aquel[ea]|mesm[oa]|same|this|that)\s+(?:canal|channel)\b/i.test(question);
  const explicitChannel = requestedChannel(question);
  const channel = explicitChannel ?? (correction || retry || sameChannel ? context.channel : undefined);
  const carriedAuthor = retry && (!explicitChannel || normalizedName(explicitChannel) === normalizedName(context.channel))
    ? context.author : undefined;
  return { channel, author: author?.trim().slice(0, 100) ?? carriedAuthor };
}

export function discordTargets(question = '', previous = []) {
  const turns = [...previous].reverse();
  return [...turns, question].reduce((context, turn) => parseTargets(turn, context), {});
}

function items(data, key) {
  const result = data?.[key] ?? data?.items ?? data;
  if (!Array.isArray(result)) throw new Error('Discord did not return a message list.');
  return result;
}

function authorMatches(author, identity) {
  if (!identity || !author) return false;
  if (channelId.test(identity)) return author.id === identity;
  return [author.username, author.global_name, author.nick]
    .some(name => typeof name === 'string' && normalizedName(name) === normalizedName(identity));
}

export async function inspectDiscordChannel(read, channel, { question, previous = [], includeText = false } = {}) {
  const target = discordTargets(question, previous);
  let name, guild;
  if (includeText) {
    const source = await read('channel', { channel_id: channel });
    name = source.name;
    guild = source.guild_id;
  }
  if (target.channel) {
    if (!guild || !channelId.test(guild)) throw new Error('discord-channel-not-found');
    const channels = items(await read('channels', { guild_id: guild }), 'channels');
    const key = normalizedName(target.channel);
    const matches = channels.filter(item => {
      if (!channelId.test(item.id) || ![0, 5].includes(item.type)) return false;
      const label = item.name?.split(/[│┃]/).at(-1);
      return item.id === target.channel || (label && normalizedName(label) === key);
    });
    if (matches.length !== 1) throw new Error(matches.length ? 'discord-channel-ambiguous' : 'discord-channel-not-found');
    channel = matches[0].id;
    name = matches[0].name;
  }

  let authorId = target.author && channelId.test(target.author) ? target.author : null;
  let mode = 'recent';
  let messages;
  if (target.author && guild && !authorId) {
    try {
      const prefix = target.author.split(/\s+/)[0];
      const members = items(await read('members', { guild_id: guild, query: prefix, limit: 15 }), 'members');
      const matches = members.filter(({ user, nick }) => authorMatches({ ...user, nick }, target.author));
      if (matches.length > 1) throw new Error('discord-author-ambiguous');
      authorId = matches[0]?.user?.id;
    } catch (error) {
      if (error.message === 'discord-author-ambiguous') throw error;
      // The bot may lack member search access. The channel history still includes author names.
    }
  }
  if (authorId && channelId.test(authorId) && guild) {
    try {
      const result = await read('search', { guild_id: guild, channel_id: [channel], author_id: [authorId], limit: 5 });
      messages = items(result, 'messages').flat();
      mode = 'search';
    } catch {
      // Some guilds cannot use indexed search. Use a bounded channel-history check.
    }
  }
  if (!messages) {
    messages = items(await read('messages', { channel_id: channel, limit: target.author ? 5 : 30 }), 'messages');
    for (let page = 1; target.author && page < 6
        && !messages.some(message => authorMatches(message.author, authorId ?? target.author)); page++) {
      const before = messages.at(-1)?.id;
      if (!channelId.test(before)) break;
      const next = items(await read('messages', { channel_id: channel, limit: 5, before }), 'messages');
      if (!next.length || next.at(-1)?.id === before) break;
      messages.push(...next);
    }
  }
  const scanned = messages.length;
  if (target.author) {
    messages = messages.filter(message => authorMatches(message.author, authorId ?? target.author));
  }
  const review = reviewDiscordMessages(messages, channel);
  if (!includeText) return review;
  const excerpts = messages.filter(message => !message.author?.bot && message.channel_id === channel
    && typeof message.content === 'string' && message.content.trim())
    .slice(0, 10)
    .reverse()
    .map(message => ({
      author: message.author?.username ?? message.author?.global_name,
      time: message.timestamp,
      text: message.content.trim().slice(0, 700),
      link: guild && channelId.test(message.id) ? 'https://discord.com/channels/' + guild + '/' + channel + '/' + message.id : undefined,
    }));
  return { ...review, excerpts, channelName: name, channel, guild, requestedAuthor: target.author, scanned, mode };
}

async function main() {
  let input = '';
  process.stdin.setEncoding('utf8');
  for await (const chunk of process.stdin) input += chunk;
  const { action, connection, channel, includeText, question, previous } = JSON.parse(input);
  if (action === 'connect') return withComposioConnect('discordbot');
  if (action === 'verify' && connection?.backend === 'composio-connect') {
    return withComposioConnect('discordbot', connection, async read => {
      const gateway = await read('verify');
      if (!gateway?.url?.startsWith('wss://gateway.discord.gg')) {
        throw new Error('Discord did not confirm a bot identity.');
      }
      return { verified: true };
    });
  }
  if (action !== 'review' || !channelId.test(channel) || connection?.backend !== 'composio-connect') {
    throw new Error('Connect a Discord bot through Composio and select a channel.');
  }
  return withComposioConnect('discordbot', connection, read =>
    inspectDiscordChannel(read, channel, { question, previous, includeText }));
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { process.stdout.write(JSON.stringify(await main())); }
  catch (error) { process.stdout.write(JSON.stringify({ error: error.message })); }
}
