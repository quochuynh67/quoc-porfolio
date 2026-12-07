import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { directRequestHint, normalizePeople, markdownDocument,
  directMessageBody, peopleFromPrivateChats } from './direct_message.mjs';

test('natural language request extracts recipient and excludes current user', () => {
  assert.equal(directRequestHint('gởi tài liệu markdown cho Quốc Huỳnh').recipientQuery,
    'Quốc Huỳnh');
  assert.deepEqual(normalizePeople({ data: { users: [
    { open_id: 'ou_self', name: 'Huỳnh Quốc' },
    { open_id: 'ou_other', name: 'Quốc Huỳnh', p2p_chat_id: 'oc_chat' },
  ] } }, 'ou_self').map(item => item.name), ['Quốc Huỳnh']);
  assert.deepEqual(peopleFromPrivateChats({ data: { chats: [
    { chat_mode: 'p2p', p2p_target_type: 'user', p2p_target_id: 'ou_other',
      chat_id: 'oc_chat', name: 'Quốc Huỳnh' },
  ] } }, 'Quốc', 'ou_self').map(item => item.id), ['ou_other']);
});

test('Markdown document stays within approved root and is unchanged in message', async () => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'agent-hub-doc-'));
  const outside = await fs.mkdtemp(path.join(os.tmpdir(), 'agent-hub-outside-'));
  try {
    const file = path.join(root, 'readme.md');
    const outsideFile = path.join(outside, 'secret.md');
    await fs.writeFile(file, '# Guide\n\nHello');
    await fs.writeFile(outsideFile, 'private');
    const doc = await markdownDocument({ markdownPath: file }, [root]);
    assert.equal(directMessageBody('Chào bạn, mình gửi tài liệu.', doc),
      'Chào bạn, mình gửi tài liệu.\n\n---\n\n# Guide\n\nHello');
    await assert.rejects(markdownDocument({ markdownPath: outsideFile }, [root]),
      /thư mục source/);
    await fs.symlink(outsideFile, path.join(root, 'linked.md'));
    await assert.rejects(markdownDocument({ markdownPath: path.join(root, 'linked.md') }, [root]),
      /thư mục source/);
    await assert.rejects(markdownDocument({ markdownText: '![x](https://example.com/a.png)' }, [root]),
      /Ảnh trong Markdown/);
  } finally {
    await Promise.all([fs.rm(root, { recursive: true, force: true }),
      fs.rm(outside, { recursive: true, force: true })]);
  }
});
