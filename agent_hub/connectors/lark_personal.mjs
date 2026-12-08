import { larkLinks } from '../lark_links.mjs';
import { looksLikeBug } from '../work_intent.mjs';
import { normalizePeople, peopleFromPrivateChats } from '../direct_message.mjs';

export function larkErrorMessage(error) {
  const raw = String(error?.message || error || '');
  if (/99991403|(?:monthly|month.s) api call quota.*exceed|quota.*month/i.test(raw)) {
    return 'Lark API trả mã 99991403 (báo vượt quota tháng); chưa xác nhận số lượt trên Lark Admin. Host sẽ thử lại sau 30 phút.';
  }
  return raw.split('\n').find(Boolean)?.slice(0, 300) || 'Lark CLI lỗi';
}

export function recordsFromCli(value) {
  const queue = [value];
  const seen = new Set();
  while (queue.length) {
    const node = queue.shift();
    if (!node || typeof node !== 'object' || seen.has(node)) continue;
    seen.add(node);
    if (Array.isArray(node)) {
      if (node.some(item => item && typeof item === 'object' &&
          (item.message_id || item.msg_type))) return node;
      queue.push(...node);
      continue;
    }
    for (const key of ['messages', 'items', 'results', 'records', 'data']) {
      if (node[key]) queue.push(node[key]);
    }
  }
  return [];
}

function messageText(message) {
  const content = message.content ?? message.body?.content ?? '';
  if (typeof content === 'string') {
    try {
      const parsed = JSON.parse(content);
      return typeof parsed.text === 'string' ? parsed.text : content;
    } catch { return content; }
  }
  if (typeof content?.text === 'string') return content.text;
  return '';
}

function messageTime(raw) {
  const value = Number(raw);
  const date = Number.isFinite(value)
      ? new Date(value < 10_000_000_000 ? value * 1000 : value)
      : new Date(raw);
  return Number.isNaN(date.getTime()) ? new Date(0).toISOString() : date.toISOString();
}

export function normalizePersonalMessage(message, mentioned = false, selfId) {
  if (!message?.message_id || !message?.chat_id || message.deleted) return null;
  if (selfId && message.sender?.id === selfId) return null;
  const text = messageText(message);
  if (!text.trim()) return null;
  return {
    source: 'lark_personal',
    targetId: message.chat_id,
    targetName: message.chat_name || message.chat_partner?.name ||
      (message.chat_type === 'p2p' ? message.sender?.name : null) || message.chat_id,
    id: message.message_id,
    threadId: message.thread_id || message.message_id,
    ...larkLinks(message, message.chat_id),
    text,
    author: message.sender?.name || message.sender?.id || 'Unknown',
    authorId: message.sender?.id || null,
    selfId: selfId || null,
    mentionedUsers: (message.mentions || []).filter(mention => /^ou_[\w-]+$/.test(mention.id || ''))
      .map(mention => ({ id: mention.id, name: mention.name || '' })),
    time: messageTime(message.create_time),
    mentionsMe: mentioned,
    isBug: looksLikeBug(text),
    senderType: message.sender?.sender_type || 'unknown',
  };
}

export function createPersonalLarkConnector({ run, options = {} }) {
  const command = options.command || 'lark-cli';
  const discoveredTargets = new Map();
  const messageCache = new Map();
  const directRecipients = new Map();
  let selfId;
  let canSend = false;
  let canSendBot = false;
  let canRead = false;
  let quotaBlockedUntil = 0;
  let lastSearchAt = 0;
  let lastResult;
  let eventConnected = false;
  const pushedMessages = new Map();
  const searchIntervalMs = Math.max(1, Number(options.searchIntervalMinutes) || 30) * 60_000;
  const lookbackDays = Math.max(1, Math.min(30, Number(options.lookbackDays) || 7));
  const includeAppMessages = options.includeAppMessages === true;
  const keywords = (options.bugKeywords || ['bug', 'lỗi', 'crash'])
      .filter(word => typeof word === 'string' && word.trim())
      .slice(0, 5);

  async function cli(args, timeout = 60_000) {
    const commandArgs = options.profile ? ['--profile', options.profile, ...args] : args;
    const output = await run(command, commandArgs, { timeout, maxOutput: 500_000 });
    const parsed = JSON.parse(output);
    if (parsed.ok === false) throw new Error(parsed.error?.message || 'Lark CLI failed');
    return parsed;
  }

  async function status() {
    try {
      const result = await cli(['auth', 'status', '--json'], 10_000);
      const user = result.identities?.user;
      selfId = user?.openId || selfId;
      const scopes = new Set(String(user?.scope || '').split(/[\s,]+/));
      canSend = scopes.has('im:message.send_as_user') && scopes.has('im:message');
      const bot = result.identities?.bot;
      canSendBot = bot?.available === true || bot?.status === 'ready';
      canRead = !user?.scope || (scopes.has('search:message') &&
        scopes.has('im:message.reactions:read'));
      for (const target of discoveredTargets.values()) target.canSend = canSend;
      return {
        id: 'lark_personal', name: 'Lark cá nhân',
        connected: user?.available === true || user?.status === 'ready',
        detail: `${user?.userName || user?.message || 'Chưa đăng nhập'}${canRead ? '' : ' · thiếu quyền đọc tin'}`,
        appId: result.appId || null,
        profile: options.profile || null,
        userOpenId: user?.openId || null,
        grantedAt: user?.grantedAt || null,
        canSend, canRead, canSendBot,
      };
    } catch (error) {
      canSend = false;
      canSendBot = false;
      canRead = false;
      return { id: 'lark_personal', name: 'Lark cá nhân', connected: false,
        detail: String(error.message || error) };
    }
  }

  async function search(query, atMe = false) {
    const start = new Date(Date.now() - lookbackDays * 86_400_000)
        .toISOString().slice(0, 19) + '+00:00';
    return cli(['im', '+messages-search', '--as', 'user', '--query', query,
      '--start', start, '--page-size', '50', '--page-limit', '2',
      '--no-reactions', '--format', 'json', ...(atMe ? ['--is-at-me'] : [])], 90_000);
  }

  async function listMessages({ forceSearch = false } = {}) {
    const connection = await status();
    if (!connection.connected) return { items: [], testItems: [], errors: [connection.detail] };
    if (!forceSearch && eventConnected && (pushedMessages.size > 0 || lastResult) &&
        Date.now() - lastSearchAt < searchIntervalMs) {
      return { ...(lastResult || { testItems: [], errors: [] }),
        items: [...new Map([...pushedMessages.values(),
        ...(lastResult?.items || [])].map(item => [item.id, item])).values()]
        .sort((a, b) => b.time.localeCompare(a.time)).slice(0, 100) };
    }
    if (!canRead) return { items: [], testItems: [], errors: [
      'Lark thiếu quyền search:message và im:message.reactions:read; cấp lại cùng quyền gửi để tải inbox.',
    ] };
    if (Date.now() < quotaBlockedUntil) return { items: [...pushedMessages.values()],
      testItems: [], errors: [larkErrorMessage('99991403')] };
    const byId = new Map();
    const testById = new Map();
    const appIds = new Set();
    const errors = [];
    function add(raw, tagged) {
      if (raw.sender?.sender_type === 'app' && !includeAppMessages) {
        if (raw.message_id) appIds.add(raw.message_id);
        return;
      }
      if (selfId && raw.sender?.id === selfId) {
        const item = normalizePersonalMessage(raw, false);
        if (item) testById.set(item.id, { ...item, selfTest: true });
        return;
      }
      const item = normalizePersonalMessage(raw, tagged, selfId);
      if (item && !byId.has(item.id)) byId.set(item.id, item);
    }
    try {
      const result = await search('', true);
      for (const raw of recordsFromCli(result)) {
        const tagged = raw.mentions?.some(mention =>
          mention.id === selfId || mention.id === 'all') ?? false;
        add(raw, tagged);
      }
    } catch (error) {
      const detail = larkErrorMessage(error);
      if (detail.includes('99991403')) quotaBlockedUntil = Date.now() + 30 * 60_000;
      errors.push(`Lark @me: ${detail}`);
    }
    if (quotaBlockedUntil > Date.now()) return { items: [...pushedMessages.values()],
      testItems: [], errors };
    for (const keyword of keywords) {
      try {
        const result = await search(keyword);
        for (const raw of recordsFromCli(result)) {
          add(raw, false);
        }
      } catch (error) {
        const detail = larkErrorMessage(error);
        if (detail.includes('99991403')) quotaBlockedUntil = Date.now() + 30 * 60_000;
        errors.push(`Lark ${keyword}: ${detail}`);
        if (quotaBlockedUntil > Date.now()) break;
      }
    }
    const items = [...byId.values()].sort((a, b) => b.time.localeCompare(a.time)).slice(0, 100);
    const testItems = [...testById.values()].sort((a, b) => b.time.localeCompare(a.time)).slice(0, 10);
    for (const item of [...items, ...testItems]) {
      messageCache.set(item.id, item);
      discoveredTargets.set(item.targetId, {
        id: item.targetId, name: item.targetName, kind: 'chat', source: 'lark_personal',
        canSend,
      });
    }
    lastSearchAt = Date.now();
    lastResult = { items, testItems, errors,
      diagnostics: { selfMessages: testById.size, appMessages: appIds.size } };
    return { ...lastResult, items: [...new Map([...pushedMessages.values(), ...items]
      .map(item => [item.id, item])).values()]
      .sort((a, b) => b.time.localeCompare(a.time)).slice(0, 100) };
  }

  function ingestEvent(event) {
    if (!event || event.type !== 'im.message.receive_v1' ||
        !/^om_[\w-]+$/.test(event.message_id || '') ||
        !/^oc_[\w-]+$/.test(event.chat_id || '') ||
        event.sender_type === 'bot' || event.sender_id === selfId) return null;
    const raw = { message_id: event.message_id, chat_id: event.chat_id,
      chat_type: event.chat_type, content: event.content,
      create_time: event.create_time, thread_id: event.thread_id || event.root_id,
      sender: { id: event.sender_id, sender_type: 'user' },
      mentions: Array.isArray(event.mentions) ? event.mentions : [] };
    const tagged = event.chat_type === 'p2p' || raw.mentions.some(mention =>
      mention.id === selfId || mention.id === options.botOpenId || mention.id === 'all');
    const item = normalizePersonalMessage(raw, tagged, selfId);
    if (!item) return null;
    pushedMessages.set(item.id, item);
    messageCache.set(item.id, item);
    discoveredTargets.set(item.targetId, { id: item.targetId, name: item.targetName,
      kind: 'chat', source: 'lark_personal', canSend });
    while (pushedMessages.size > 100) pushedMessages.delete(pushedMessages.keys().next().value);
    return item;
  }

  async function getThread(targetId, threadId) {
    if (!discoveredTargets.has(targetId)) throw new Error('Unknown Lark chat');
    const original = messageCache.get(threadId) ||
      [...messageCache.values()].find(item => item.threadId === threadId && item.targetId === targetId);
    let messages = [];
    try {
      const result = await cli(['im', '+threads-messages-list', '--thread', threadId,
        '--as', original && pushedMessages.has(original.id) ? 'bot' : 'user',
        '--page-size', '50', '--page-limit', '2',
        '--no-reactions', '--format', 'json'], 90_000);
      messages = recordsFromCli(result).map(raw => ({
        id: raw.message_id, text: messageText(raw),
        author: raw.sender?.name || raw.sender?.id || 'Unknown',
        authorId: raw.sender?.id || null,
        self: !!selfId && raw.sender?.id === selfId,
        time: messageTime(raw.create_time),
      }));
    } catch (error) {
      throw new Error(`Không đọc được thread Lark mới nhất: ${larkErrorMessage(error)}`);
    }
    if (original && !messages.some(item => item.id === original.id)) {
      messages.unshift({ id: original.id, text: original.text,
        author: original.author, authorId: original.authorId,
        self: false, time: original.time });
    }
    return messages;
  }

  async function downloadImages(messageId, outputDir) {
    const message = messageCache.get(messageId);
    if (!message) throw new Error('Tin nhắn Lark chưa được tải');
    const keys = [...message.text.matchAll(/!\[Image\]\((img_[a-zA-Z0-9_-]+)\)/g)]
        .map(match => match[1]).slice(0, 3);
    const paths = [];
    for (const [index, key] of keys.entries()) {
      const output = `${outputDir}/lark-image-${index + 1}.png`;
      const result = await cli(['im', '+messages-resources-download', '--as', 'user',
        '--message-id', messageId, '--file-key', key, '--type', 'image',
        '--output', output, '--format', 'json'], 60_000);
      if (result.data?.saved_path) paths.push(result.data.saved_path);
    }
    return paths;
  }

  async function sendMessage({ targetId, replyTo, text, idempotencyKey, sendAs = 'user' }) {
    if (!['user', 'bot'].includes(sendAs)) throw new Error('Danh tính gửi Lark không hợp lệ');
    if (sendAs === 'bot' && !canSendBot) {
      await status();
      if (!canSendBot) throw new Error('Lark bot chưa sẵn sàng trong profile CLI này');
    }
    if (sendAs === 'user' && !canSend) throw new Error('Lark chưa cấp quyền gửi bằng tài khoản cá nhân');
    if (!discoveredTargets.has(targetId)) throw new Error('Unknown Lark chat');
    if (replyTo) {
      const original = messageCache.get(replyTo);
      if (!original || original.targetId !== targetId) {
        throw new Error('Tin nhắn trả lời không thuộc chat đã chọn');
      }
      return cli(['im', '+messages-reply', '--as', sendAs, '--message-id', replyTo,
        '--text', text, '--reply-in-thread',
        ...(idempotencyKey ? ['--idempotency-key', idempotencyKey] : []),
        '--format', 'json'], 30_000);
    }
    if (sendAs === 'bot') throw new Error('Bot chỉ gửi trong thread đã chọn');
    return cli(['im', '+messages-send', '--as', 'user', '--chat-id', targetId,
      '--text', text, '--format', 'json'], 30_000);
  }

  async function findPeople(query) {
    const name = String(query || '').trim();
    if (name.length < 2 || name.length > 50) throw new Error('Nhập ít nhất 2 ký tự tên người nhận');
    await status();
    let people;
    try {
      const result = await cli(['contact', '+search-user', '--query', name,
        '--as', 'user', '--page-size', '20', '--format', 'json'], 30_000);
      people = normalizePeople(result, selfId);
    } catch (error) {
      if (!/contact:user:search|missing required scope/i.test(String(error.message || error))) throw error;
      const result = await cli(['im', '+chat-list', '--as', 'user', '--types', 'p2p',
        '--sort', 'active_time', '--page-size', '100', '--page-all',
        '--page-limit', '3', '--format', 'json'], 30_000);
      people = peopleFromPrivateChats(result, name, selfId);
    }
    for (const person of people) directRecipients.set(person.id, person);
    return people;
  }

  async function directContext(recipientId) {
    const person = directRecipients.get(recipientId);
    if (!person) throw new Error('Hãy tìm và chọn lại người nhận trong danh bạ');
    if (!person.p2pChatId) return { person, messages: [], note: 'Chưa có lịch sử chat riêng để học cách trao đổi' };
    try {
      const result = await cli(['im', '+chat-messages-list', '--as', 'user',
        '--chat-id', person.p2pChatId, '--order', 'desc', '--page-size', '20',
        '--no-reactions', '--format', 'json'], 30_000);
      const messages = recordsFromCli(result)
        .filter(item => item.sender?.sender_type !== 'app')
        .slice(0, 20).reverse().map(item => ({
          author: item.sender?.id === selfId ? 'Bạn' : person.name,
          text: messageText(item).slice(0, 1000),
        })).filter(item => item.text.trim());
      return { person, messages, note: messages.length
        ? `Đã đọc ${messages.length} tin gần đây trong chat riêng`
        : 'Chưa có tin nhắn riêng để tham khảo' };
    } catch (error) {
      return { person, messages: [], note: `Không đọc được lịch sử chat: ${larkErrorMessage(error)}` };
    }
  }

  async function sendDirect({ recipientId, markdown, idempotencyKey }) {
    if (!directRecipients.has(recipientId) || recipientId === selfId) {
      throw new Error('Người nhận chưa được xác minh trong danh bạ');
    }
    await status();
    if (!canSend) throw new Error('Lark chưa cấp quyền gửi bằng tài khoản cá nhân');
    return cli(['im', '+messages-send', '--as', 'user', '--user-id', recipientId,
      '--markdown', markdown,
      ...(idempotencyKey ? ['--idempotency-key', idempotencyKey] : []),
      '--format', 'json'], 30_000);
  }

  return {
    id: 'lark_personal', status, listMessages, getThread,
    downloadImages,
    listTargets: () => [...discoveredTargets.values()],
    hasTarget: id => discoveredTargets.has(id),
    sendMessage,
    ingestEvent,
    setEventConnected: value => { eventConnected = value === true; },
    findPeople, directContext, sendDirect,
  };
}
