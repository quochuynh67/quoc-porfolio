import test from 'node:test';
import assert from 'node:assert/strict';
import { createPersonalLarkConnector, normalizePersonalMessage, recordsFromCli } from './lark_personal.mjs';
import { relatedIssues } from '../bug_links.mjs';

test('normalizes personal Lark mentions and links only evidenced issues', () => {
  const raw = { message_id: 'om_1', chat_id: 'oc_1', chat_name: 'Dev team',
    content: { text: 'Bạn xem bug #42 đăng nhập bị timeout nhé' },
    message_app_link: 'https://applink.larksuite.com/client/chat/open?openChatId=oc_1&position=7',
    sender: { name: 'Minh' }, create_time: '1796380000000' };
  const item = normalizePersonalMessage(raw, true, 'ou_self');
  assert.equal(item.mentionsMe, true);
  assert.equal(item.isBug, true);
  assert.equal(item.targetName, 'Dev team');
  assert.equal(item.messageUrl, raw.message_app_link);
  assert.deepEqual(relatedIssues(item, [
    { repo: 'app', number: 42, title: 'Login timeout' },
    { repo: 'app', number: 99, title: 'Media export crash' },
  ]).map(match => match.number), [42]);
});

test('does not treat messages sent by the user as work assigned by others', () => {
  const raw = { message_id: 'om_self', chat_id: 'oc_1', content: 'check bug #42',
    sender: { id: 'ou_self', name: 'Me' }, create_time: '1796380000000' };
  assert.equal(normalizePersonalMessage(raw, true, 'ou_self'), null);
});

test('shows self mentions separately as connection tests', async () => {
  const run = async (_command, args) => args[0] === 'auth'
    ? JSON.stringify({ identities: { user: { status: 'ready', openId: 'ou_self' } } })
    : JSON.stringify({ ok: true, data: { messages: [{ message_id: 'om_self', chat_id: 'oc_1',
      content: 'bug #42', sender: { id: 'ou_self', sender_type: 'user', name: 'Me' },
      mentions: [{ id: 'ou_self' }], create_time: '1796380000000' }] } });
  const connector = createPersonalLarkConnector({ run, options: { bugKeywords: ['bug'] } });
  const result = await connector.listMessages();
  assert.equal(result.items.length, 0);
  assert.equal(result.testItems.length, 1);
  assert.equal(result.testItems[0].selfTest, true);
  assert.equal(result.diagnostics.selfMessages, 1);
  assert.deepEqual((await connector.getThread('oc_1', 'om_self')).map(item => item.text), ['bug #42']);
});

test('hides app notifications from the work inbox by default', async () => {
  const run = async (_command, args) => args[0] === 'auth'
    ? JSON.stringify({ identities: { user: { status: 'ready', openId: 'ou_self' } } })
    : JSON.stringify({ ok: true, data: { messages: [{ message_id: 'om_app', chat_id: 'oc_1',
      content: 'App setup', sender: { id: 'ou_app', sender_type: 'app', name: 'Platform' },
      mentions: [{ id: 'ou_self' }], create_time: '1796380000000' }] } });
  const connector = createPersonalLarkConnector({ run });
  assert.equal((await connector.listMessages()).items.length, 0);
  const connectorWithApps = createPersonalLarkConnector({ run,
    options: { includeAppMessages: true } });
  assert.equal((await connectorWithApps.listMessages()).items.length, 1);
});

test('connector searches mentions and bug words as personal identity, deduplicates, and keeps thread context', async () => {
  const calls = [];
  const message = { message_id: 'om_1', chat_id: 'oc_1', chat_name: 'Dev team',
    content: 'lỗi #42', sender: { id: 'ou_other', name: 'Minh' },
    mentions: [{ id: 'ou_self' }], create_time: '1796380000000' };
  const run = async (_command, args) => {
    calls.push(args);
    if (args[0] === 'auth') return JSON.stringify({ identities: { user: { status: 'ready', available: true, openId: 'ou_self' } } });
    if (args.includes('+messages-search')) return JSON.stringify({ ok: true, data: { messages: [message] } });
    return JSON.stringify({ ok: true, data: { messages: [] } });
  };
  const connector = createPersonalLarkConnector({ run, options: { bugKeywords: ['lỗi'] } });
  const result = await connector.listMessages();
  assert.equal(result.items.length, 1);
  assert.equal(result.items[0].mentionsMe, true);
  assert.equal(connector.listTargets()[0].canSend, false);
  assert.equal(calls.filter(args => args.includes('+messages-search')).length, 2);
  assert(calls.every(args => !args.includes('--as') || args.includes('user')));
  assert.deepEqual((await connector.getThread('oc_1', 'om_1')).map(item => item.text), ['lỗi #42']);
  await assert.rejects(connector.sendMessage({}), /quyền gửi/);
});

test('quota errors pause repeated searches and prevent replies without fresh thread context', async () => {
  let searches = 0;
  const message = { message_id: 'om_1', chat_id: 'oc_1', content: 'bug login',
    sender: { id: 'ou_other', name: 'Minh' }, create_time: '1796380000000' };
  let quota = false;
  const run = async (_command, args) => {
    if (args[0] === 'auth') return JSON.stringify({ identities: { user: {
      status: 'ready', openId: 'ou_self' } } });
    if (args.includes('+messages-search')) {
      searches++;
      if (quota) throw new Error('{"code":99991403,"message":"This month\'s API call quota has been exceeded"}');
      return JSON.stringify({ ok: true, data: { messages: [message] } });
    }
    if (args.includes('+threads-messages-list')) throw new Error('Thread API unavailable');
    return JSON.stringify({ ok: true, data: {} });
  };
  const connector = createPersonalLarkConnector({ run, options: { bugKeywords: ['bug'] } });
  await connector.listMessages();
  await assert.rejects(connector.getThread('oc_1', 'om_1'), /Không đọc được thread Lark mới nhất/);
  quota = true;
  const first = await connector.listMessages();
  assert.equal(first.errors.length, 1);
  assert.match(first.errors[0], /99991403/);
  const count = searches;
  await connector.listMessages();
  assert.equal(searches, count);
});

test('replies to a discovered Lark message as the authorized user only with send scopes', async () => {
  const calls = [];
  const message = { message_id: 'om_bug', chat_id: 'oc_team', content: 'bug login',
    sender: { id: 'ou_reporter', name: 'Reporter' }, mentions: [{ id: 'ou_self' }],
    create_time: '1796380000000' };
  const run = async (_command, args) => {
    calls.push(args);
    if (args[0] === 'auth') return JSON.stringify({ identities: { user: {
      status: 'ready', openId: 'ou_self',
      scope: 'search:message im:message.reactions:read im:message:readonly im:message.send_as_user im:message',
    } } });
    if (args.includes('+messages-search')) return JSON.stringify({ ok: true, data: { messages: [message] } });
    return JSON.stringify({ ok: true, data: { message_id: 'om_reply' } });
  };
  const connector = createPersonalLarkConnector({ run, options: { bugKeywords: [] } });
  await connector.listMessages();
  assert.equal(connector.listTargets()[0].canSend, true);
  await assert.rejects(connector.sendMessage({ targetId: 'oc_team', replyTo: 'om_other', text: 'Hello' }), /không thuộc/);
  await connector.sendMessage({ targetId: 'oc_team', replyTo: 'om_bug', text: 'Đã nhận lỗi' });
  const sent = calls.at(-1);
  assert(sent.includes('+messages-reply'));
  assert(sent.includes('--reply-in-thread'));
  assert.deepEqual(sent.slice(sent.indexOf('--as'), sent.indexOf('--as') + 2), ['--as', 'user']);
});

test('replies as bot only when bot identity is ready and never falls back to user', async () => {
  const calls = [];
  let botReady = true;
  const run = async (_command, args) => {
    calls.push(args);
    if (args.includes('auth')) return JSON.stringify({ identities: {
      user: { status: 'ready', openId: 'ou_self' },
      bot: { status: botReady ? 'ready' : 'unavailable' },
    } });
    if (args.includes('+messages-search')) return JSON.stringify({ ok: true, data: {
      messages: [{ message_id: 'om_bug', chat_id: 'oc_team', content: 'bug',
        sender: { id: 'ou_reporter' }, create_time: '1796380000000' }],
    } });
    return JSON.stringify({ ok: true, data: { message_id: 'om_reply' } });
  };
  const connector = createPersonalLarkConnector({ run, options: { bugKeywords: ['bug'] } });
  await connector.listMessages();
  await connector.sendMessage({ targetId: 'oc_team', replyTo: 'om_bug',
    text: 'Đã kiểm tra', sendAs: 'bot' });
  assert.deepEqual(calls.at(-1).slice(2, 6), ['--as', 'bot', '--message-id', 'om_bug']);
  botReady = false;
  await connector.status();
  const count = calls.length;
  await assert.rejects(connector.sendMessage({ targetId: 'oc_team', replyTo: 'om_bug',
    text: 'Không gửi', sendAs: 'bot' }), /bot chưa sẵn sàng/);
  assert(calls.slice(count).every(args => !args.includes('+messages-reply')));
});

test('ingests bot-visible events without another message search during cache window', async () => {
  let searches = 0;
  const calls = [];
  const run = async (_command, args) => {
    calls.push(args);
    if (args.includes('auth')) return JSON.stringify({ identities: {
      user: { status: 'ready', openId: 'ou_self',
        scope: 'search:message im:message.reactions:read' },
      bot: { status: 'ready' },
    } });
    if (args.includes('+messages-search')) searches++;
    return JSON.stringify({ ok: true, data: { messages: [] } });
  };
  const connector = createPersonalLarkConnector({ run, options: {
    eventsEnabled: true, searchIntervalMinutes: 30, bugKeywords: ['bug'],
  } });
  await connector.listMessages();
  assert.equal(searches, 2);
  connector.setEventConnected(true);
  const pushed = connector.ingestEvent({ type: 'im.message.receive_v1',
    message_id: 'om_live', chat_id: 'oc_team', sender_id: 'ou_other',
    sender_type: 'user', content: 'bug đăng nhập', create_time: '1796380000000',
    mentions: [{ id: 'ou_self', name: 'Me' }] });
  assert.equal(pushed.mentionsMe, true);
  const result = await connector.listMessages();
  assert.equal(result.items[0].id, 'om_live');
  assert.equal(searches, 2);
  // The stream's message is stored as a discovered target for thread reads.
  assert.deepEqual((await connector.getThread('oc_team', 'om_live')).map(item => item.id), ['om_live']);
  assert(calls.at(-1).includes('bot'));
  assert.equal(connector.ingestEvent({ type: 'im.message.receive_v1',
    message_id: 'om_bot', chat_id: 'oc_team', sender_type: 'bot' }), null);
  assert.equal(connector.ingestEvent({ type: 'im.message.receive_v1',
    message_id: 'om_dm', chat_id: 'oc_dm', chat_type: 'p2p',
    sender_id: 'ou_customer', sender_type: 'user', content: 'Cho hỏi dự án này?',
    create_time: '1796380001000' }).mentionsMe, true);
});

test('downloads only image keys from the selected Lark message for analysis', async () => {
  const calls = [];
  const message = { message_id: 'om_bug', chat_id: 'oc_team',
    content: '![Image](img_v3_example) loading mãi',
    sender: { id: 'ou_self', name: 'Me' }, create_time: '1796380000000' };
  const run = async (_command, args) => {
    calls.push(args);
    if (args[0] === 'auth') return JSON.stringify({ identities: { user: {
      status: 'ready', openId: 'ou_self',
    } } });
    if (args.includes('+messages-search')) return JSON.stringify({ ok: true, data: { messages: [message] } });
    if (args.includes('+messages-resources-download')) return JSON.stringify({ ok: true,
      data: { saved_path: args[args.indexOf('--output') + 1] } });
    return JSON.stringify({ ok: true, data: { messages: [] } });
  };
  const connector = createPersonalLarkConnector({ run, options: { bugKeywords: ['loading'] } });
  await connector.listMessages();
  assert.deepEqual(await connector.downloadImages('om_bug', '/tmp/agent-hub-test'),
    ['/tmp/agent-hub-test/lark-image-1.png']);
  const download = calls.find(args => args.includes('+messages-resources-download'));
  assert.deepEqual(download.slice(download.indexOf('--message-id'), download.indexOf('--message-id') + 2),
    ['--message-id', 'om_bug']);
  assert.deepEqual(download.slice(download.indexOf('--file-key'), download.indexOf('--file-key') + 2),
    ['--file-key', 'img_v3_example']);
  await assert.rejects(connector.downloadImages('om_other', '/tmp/agent-hub-test'), /chưa được tải/);
});

test('direct message resolves a distinct contact, reads prior chat, and sends as user', async () => {
  const calls = [];
  const run = async (_command, args) => {
    calls.push(args);
    if (args.includes('status')) return JSON.stringify({ appId: 'cli_test',
      identities: { user: { status: 'ready', openId: 'ou_self',
        scope: 'im:message.send_as_user im:message search:message im:message.reactions:read' } } });
    if (args.includes('+search-user')) return JSON.stringify({ ok: true, data: { users: [
      { open_id: 'ou_self', name: 'Huỳnh Quốc' },
      { open_id: 'ou_recipient', name: 'Quốc Huỳnh', p2p_chat_id: 'oc_private' },
    ] } });
    if (args.includes('+chat-messages-list')) return JSON.stringify({ ok: true,
      data: { messages: [{ message_id: 'om_1', chat_id: 'oc_private',
        content: 'Mình thích bản tóm tắt ngắn', sender: { id: 'ou_recipient' } }] } });
    return JSON.stringify({ ok: true, data: { message_id: 'om_sent' } });
  };
  const connector = createPersonalLarkConnector({ run });
  await assert.rejects(connector.sendDirect({ recipientId: 'ou_recipient', markdown: 'hi' }),
    /chưa được xác minh/);
  const people = await connector.findPeople('Quốc Huỳnh');
  assert.deepEqual(people.map(item => item.id), ['ou_recipient']);
  const context = await connector.directContext('ou_recipient');
  assert.equal(context.messages[0].text, 'Mình thích bản tóm tắt ngắn');
  await connector.sendDirect({ recipientId: 'ou_recipient', markdown: 'Chào bạn\n\n# Tài liệu',
    idempotencyKey: 'draft-1' });
  const sent = calls.at(-1);
  assert(sent.includes('--user-id') && sent.includes('ou_recipient'));
  assert(sent.includes('--as') && sent.includes('user'));
  assert(sent.includes('--markdown'));
});

test('direct lookup falls back to existing private chats when directory scope is missing', async () => {
  const run = async (_command, args) => {
    if (args.includes('status')) return JSON.stringify({ identities: { user: {
      status: 'ready', openId: 'ou_self' } } });
    if (args.includes('+search-user')) throw new Error('missing required scope(s): contact:user:search');
    return JSON.stringify({ ok: true, data: { chats: [
      { chat_mode: 'p2p', p2p_target_type: 'user', p2p_target_id: 'ou_other',
        chat_id: 'oc_private', name: 'Quốc Huỳnh' },
      { chat_mode: 'p2p', p2p_target_type: 'user', p2p_target_id: 'ou_self',
        chat_id: 'oc_self', name: 'Huỳnh Quốc' },
    ] } });
  };
  const connector = createPersonalLarkConnector({ run });
  assert.deepEqual((await connector.findPeople('Quốc Huỳnh')).map(item => item.id),
    ['ou_other']);
});

test('reports when a new send token lacks inbox read scopes', async () => {
  const run = async () => JSON.stringify({ identities: { user: {
    status: 'ready', userName: 'Huỳnh Quốc',
    scope: 'im:message.send_as_user im:message',
  } } });
  const connector = createPersonalLarkConnector({ run });
  assert.equal((await connector.status()).canRead, false);
  assert.match((await connector.listMessages()).errors[0], /thiếu quyền/);
});

test('selects a named Lark profile without changing the global CLI profile', async () => {
  const calls = [];
  const run = async (_command, args) => {
    calls.push(args);
    return JSON.stringify({ identities: { user: { status: 'ready', userName: 'Huỳnh Quốc' } } });
  };
  const connector = createPersonalLarkConnector({ run, options: { profile: 'huynh-quoc' } });
  await connector.status();
  assert.deepEqual(calls[0].slice(0, 3), ['--profile', 'huynh-quoc', 'auth']);
});

test('recognizes nested CLI message envelopes', () => {
  assert.equal(recordsFromCli({ ok: true, data: { items: [{ message_id: 'om_x' }] } }).length, 1);
});
