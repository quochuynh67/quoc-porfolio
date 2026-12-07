const hosts = new Set(['applink.larksuite.com', 'applink.feishu.cn']);

export function larkLinks(message, chatId) {
  if (!/^oc_[\w-]+$/.test(chatId || '')) return {};
  const raw = message?.message_app_link;
  if (typeof raw === 'string') {
    try {
      const url = new URL(raw);
      if (url.protocol === 'https:' && hosts.has(url.hostname) &&
          url.pathname === '/client/chat/open' &&
          url.searchParams.get('openChatId') === chatId &&
          url.searchParams.has('position')) {
        return { messageUrl: url.toString() };
      }
    } catch { /* Fall back to the conversation link. */ }
  }
  const position = Number(message?.message_position);
  const url = new URL('https://applink.larksuite.com/client/chat/open');
  url.searchParams.set('openChatId', chatId);
  if (Number.isSafeInteger(position) && position >= 0 &&
      message?.message_position != null) {
    url.searchParams.set('position', String(position));
    return { messageUrl: url.toString() };
  }
  return { chatUrl: url.toString() };
}
