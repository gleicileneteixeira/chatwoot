export const INBOX_TYPES = {
  WEB: 'Channel::WebWidget',
  FB: 'Channel::FacebookPage',
  TWITTER: 'Channel::TwitterProfile',
  TWILIO: 'Channel::TwilioSms',
  WHATSAPP: 'Channel::Whatsapp',
  API: 'Channel::Api',
  EMAIL: 'Channel::Email',
  TELEGRAM: 'Channel::Telegram',
  LINE: 'Channel::Line',
  SMS: 'Channel::Sms',
  INSTAGRAM: 'Channel::Instagram',
  TIKTOK: 'Channel::Tiktok',
  TIKTOK_LITE: 'Channel::TiktokLite',
  WHATSAPP_LITE: 'Channel::WhatsappLite',
  NOTIFICA_ME: 'Channel::NotificaMe',
  VOICE: 'Channel::Voice',
  INTERNAL: 'Channel::Internal',
};

// Short channel-type slugs used to identify a channel without leaning on its
// Channel:: class name — e.g. onboarding channel cards and OAuth provider maps.
export const CHANNEL_TYPES = {
  WEBSITE: 'website',
  WHATSAPP: 'whatsapp',
  FACEBOOK: 'facebook',
  INSTAGRAM: 'instagram',
  TIKTOK: 'tiktok',
  TELEGRAM: 'telegram',
  LINE: 'line',
  GMAIL: 'gmail',
  OUTLOOK: 'outlook',
  SMS: 'sms',
  API: 'api',
  VOICE: 'voice',
  EMAIL: 'email',
};

// Add providers here as they gain voice capability (e.g., WhatsApp Cloud, Twilio WhatsApp)
export const VOICE_CALL_PROVIDERS = {
  TWILIO: 'twilio',
};

export const getVoiceCallProvider = inbox => {
  if (!inbox) return null;

  // Callers pass either snake_case (raw API) or camelCase (after camelcaseKeys) shapes.
  const channelType = inbox.channel_type || inbox.channelType;
  const voiceEnabled = inbox.voice_enabled || inbox.voiceEnabled;

  if (channelType === INBOX_TYPES.TWILIO && voiceEnabled) {
    return VOICE_CALL_PROVIDERS.TWILIO;
  }

  return null;
};

export const isVoiceCallEnabled = inbox => getVoiceCallProvider(inbox) !== null;

export const TWILIO_CHANNEL_MEDIUM = {
  WHATSAPP: 'whatsapp',
  SMS: 'sms',
};

const INBOX_ICON_MAP_FILL = {
  [INBOX_TYPES.WEB]: 'i-ri-global-fill',
  [INBOX_TYPES.FB]: 'i-ri-messenger-fill',
  [INBOX_TYPES.TWITTER]: 'i-ri-twitter-x-fill',
  [INBOX_TYPES.WHATSAPP]: 'i-ri-whatsapp-fill',
  [INBOX_TYPES.API]: 'i-ri-cloudy-fill',
  [INBOX_TYPES.EMAIL]: 'i-ri-mail-fill',
  [INBOX_TYPES.TELEGRAM]: 'i-ri-telegram-fill',
  [INBOX_TYPES.LINE]: 'i-ri-line-fill',
  [INBOX_TYPES.INSTAGRAM]: 'i-ri-instagram-fill',
  [INBOX_TYPES.TIKTOK]: 'i-ri-tiktok-fill',
  [INBOX_TYPES.TIKTOK_LITE]: 'i-ri-tiktok-fill',
  [INBOX_TYPES.WHATSAPP_LITE]: 'i-ri-whatsapp-fill',
  [INBOX_TYPES.NOTIFICA_ME]: 'i-ri-instagram-fill',
  [INBOX_TYPES.VOICE]: 'i-ri-phone-fill',
  [INBOX_TYPES.INTERNAL]: 'i-ri-chat-1-fill',
};

const DEFAULT_ICON_FILL = 'i-ri-chat-1-fill';

const INBOX_ICON_MAP_LINE = {
  [INBOX_TYPES.WEB]: 'i-ri-global-line',
  [INBOX_TYPES.FB]: 'i-ri-messenger-line',
  [INBOX_TYPES.TWITTER]: 'i-ri-twitter-x-line',
  [INBOX_TYPES.WHATSAPP]: 'i-ri-whatsapp-line',
  [INBOX_TYPES.API]: 'i-ri-cloudy-line',
  [INBOX_TYPES.EMAIL]: 'i-ri-mail-line',
  [INBOX_TYPES.TELEGRAM]: 'i-ri-telegram-line',
  [INBOX_TYPES.LINE]: 'i-ri-line-line',
  [INBOX_TYPES.INSTAGRAM]: 'i-ri-instagram-line',
  [INBOX_TYPES.TIKTOK]: 'i-ri-tiktok-line',
  [INBOX_TYPES.TIKTOK_LITE]: 'i-ri-tiktok-line',
  [INBOX_TYPES.WHATSAPP_LITE]: 'i-ri-whatsapp-line',
  [INBOX_TYPES.NOTIFICA_ME]: 'i-ri-instagram-fill',
  [INBOX_TYPES.VOICE]: 'i-ri-phone-line',
  [INBOX_TYPES.INTERNAL]: 'i-ri-chat-1-line',
};

const DEFAULT_ICON_LINE = 'i-ri-chat-1-line';

export const getInboxSource = (type, phoneNumber, inbox) => {
  switch (type) {
    case INBOX_TYPES.WEB:
      return inbox.website_url || '';

    case INBOX_TYPES.TWILIO:
    case INBOX_TYPES.WHATSAPP:
      return phoneNumber || '';

    case INBOX_TYPES.EMAIL:
      return inbox.email || '';

    default:
      return '';
  }
};
export const getReadableInboxByType = (type, phoneNumber) => {
  switch (type) {
    case INBOX_TYPES.WEB:
      return 'livechat';

    case INBOX_TYPES.FB:
      return 'facebook';

    case INBOX_TYPES.TWITTER:
      return 'twitter';

    case INBOX_TYPES.TWILIO:
      return phoneNumber?.startsWith('whatsapp') ? 'whatsapp' : 'sms';

    case INBOX_TYPES.WHATSAPP:
      return 'whatsapp';

    case INBOX_TYPES.API:
      return 'api';

    case INBOX_TYPES.EMAIL:
      return 'email';

    case INBOX_TYPES.TELEGRAM:
      return 'telegram';

    case INBOX_TYPES.NOTIFICA_ME:
      return 'notifica_me';

    case INBOX_TYPES.LINE:
      return 'line';

    case INBOX_TYPES.TIKTOK:
      return 'tiktok';

    case INBOX_TYPES.TIKTOK_LITE:
      return 'tiktok_lite';

    case INBOX_TYPES.WHATSAPP_LITE:
      return 'whatsapp_lite';

    case INBOX_TYPES.VOICE:
      return 'voice';

    case INBOX_TYPES.INTERNAL:
      return 'internal';

    default:
      return 'chat';
  }
};

export const getInboxClassByType = (type, phoneNumber) => {
  switch (type) {
    case INBOX_TYPES.WEB:
      return 'globe-desktop';

    case INBOX_TYPES.FB:
      return 'brand-facebook';

    case INBOX_TYPES.TWITTER:
      return 'brand-twitter';

    case INBOX_TYPES.TWILIO:
      return phoneNumber?.startsWith('whatsapp')
        ? 'brand-whatsapp'
        : 'brand-sms';

    case INBOX_TYPES.WHATSAPP:
      return 'brand-whatsapp';

    case INBOX_TYPES.API:
      return 'cloud';

    case INBOX_TYPES.EMAIL:
      return 'mail';

    case INBOX_TYPES.TELEGRAM:
      return 'brand-telegram';

    case INBOX_TYPES.LINE:
      return 'brand-line';

    case INBOX_TYPES.INSTAGRAM:
      return 'brand-instagram';

    case INBOX_TYPES.TIKTOK:
      return 'brand-tiktok';

    case INBOX_TYPES.WHATSAPP_LITE:
      return 'brand-whatsapp';

    default:
      return 'chat';
  }
};

export const getInboxIconByType = (type, medium, variant = 'fill') => {
  const iconMap =
    variant === 'fill' ? INBOX_ICON_MAP_FILL : INBOX_ICON_MAP_LINE;
  const defaultIcon =
    variant === 'fill' ? DEFAULT_ICON_FILL : DEFAULT_ICON_LINE;

  // Special case for Twilio (whatsapp and sms)
  if (type === INBOX_TYPES.TWILIO && medium === 'whatsapp') {
    return iconMap[INBOX_TYPES.WHATSAPP];
  }

  return iconMap[type] ?? defaultIcon;
};

export const getInboxWarningIconClass = (type, reauthorizationRequired) => {
  const allowedInboxTypes = [INBOX_TYPES.FB, INBOX_TYPES.EMAIL];
  if (allowedInboxTypes.includes(type) && reauthorizationRequired) {
    return 'warning';
  }
  return '';
};

// Official channel bubble colors (owner request 2026-12-18): outgoing is
// the channel's saturated shade with white writing, incoming a light tint
// of the same hue (dark tint in dark theme) so sent vs received reads at a
// glance. Literal classes so Tailwind keeps them. Channels without an
// official color return null and fall back to the system color.
const CHANNEL_BUBBLE_CLASSES = {
  [INBOX_TYPES.WHATSAPP]: {
    outgoing: 'bg-[#075E54] dark:bg-[#005C4B] text-white',
    incoming:
      'bg-[#E7F6EC] text-[#0B3D2E] border border-[#BFE3CC] dark:bg-[#17352E] dark:text-[#E9EDEF] dark:border-[#2A4A42]',
  },
  [INBOX_TYPES.WHATSAPP_LITE]: {
    outgoing: 'bg-[#075E54] dark:bg-[#005C4B] text-white',
    incoming:
      'bg-[#E7F6EC] text-[#0B3D2E] border border-[#BFE3CC] dark:bg-[#17352E] dark:text-[#E9EDEF] dark:border-[#2A4A42]',
  },
  [INBOX_TYPES.TELEGRAM]: {
    outgoing: 'bg-[#1773A6] dark:bg-[#1773A6] text-white',
    incoming:
      'bg-[#E8F4FB] text-[#0F4C75] border border-[#BFE0F2] dark:bg-[#1E2C3A] dark:text-[#E6F2FA] dark:border-[#2E4356]',
  },
  [INBOX_TYPES.INSTAGRAM]: {
    outgoing:
      'bg-[linear-gradient(135deg,#833AB4,#C13584_55%,#D81B60)] text-white',
    incoming:
      'bg-[#FDF0F5] text-[#7A1E4F] border border-[#F5C6DA] dark:bg-[#33182B] dark:text-[#FCE7F3] dark:border-[#4D2440]',
  },
  [INBOX_TYPES.TIKTOK]: {
    outgoing: 'bg-black text-white border border-[#FE2C55]',
    incoming:
      'bg-[#F1F1F2] text-[#161823] border border-[#D9D9DE] dark:bg-[#262626] dark:text-[#F1F1F2] dark:border-[#3D3D3D]',
  },
  [INBOX_TYPES.TIKTOK_LITE]: {
    outgoing: 'bg-black text-white border border-[#FE2C55]',
    incoming:
      'bg-[#F1F1F2] text-[#161823] border border-[#D9D9DE] dark:bg-[#262626] dark:text-[#F1F1F2] dark:border-[#3D3D3D]',
  },
  [INBOX_TYPES.FB]: {
    outgoing: 'bg-[#006FDB] dark:bg-[#006FDB] text-white',
    incoming:
      'bg-[#E7F3FF] text-[#0A3D75] border border-[#BFDDF7] dark:bg-[#1C2B3A] dark:text-[#E7F3FF] dark:border-[#2C4258]',
  },
  [INBOX_TYPES.TWITTER]: {
    outgoing: 'bg-black text-white',
    incoming:
      'bg-[#EFF3F4] text-[#0F1419] border border-[#CFD9DE] dark:bg-[#1D1F23] dark:text-[#E7E9EA] dark:border-[#333639]',
  },
  [INBOX_TYPES.LINE]: {
    outgoing: 'bg-[#047A34] dark:bg-[#047A34] text-white',
    incoming:
      'bg-[#E6F9EC] text-[#065F2A] border border-[#B9EAC7] dark:bg-[#14301F] dark:text-[#E6F9EC] dark:border-[#234A30]',
  },
};

export const getChannelBubbleClasses = inbox => {
  if (!inbox) return null;
  if (inbox.tiktok_lite === true || inbox.tiktokLite === true) {
    return CHANNEL_BUBBLE_CLASSES[INBOX_TYPES.TIKTOK_LITE];
  }
  const type = inbox.channel_type || inbox.channelType;
  if (type === INBOX_TYPES.TWILIO && inbox.medium === 'whatsapp') {
    return CHANNEL_BUBBLE_CLASSES[INBOX_TYPES.WHATSAPP];
  }
  if (type === INBOX_TYPES.NOTIFICA_ME) {
    return CHANNEL_BUBBLE_CLASSES[INBOX_TYPES.INSTAGRAM];
  }
  return CHANNEL_BUBBLE_CLASSES[type] ?? null;
};
