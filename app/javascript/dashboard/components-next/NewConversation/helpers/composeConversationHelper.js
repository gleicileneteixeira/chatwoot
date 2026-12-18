import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { getInboxIconByType } from 'dashboard/helper/inbox';
import camelcaseKeys from 'camelcase-keys';
import ContactAPI from 'dashboard/api/contacts';
import {
  isPhoneLikeInput,
  normalizePhoneNumberInput,
} from 'dashboard/components-next/taginput/helper/tagInputHelper.js';

const CHANNEL_PRIORITY = {
  'Channel::Email': 1,
  'Channel::Whatsapp': 2,
  'Channel::Sms': 3,
  'Channel::TwilioSms': 4,
  'Channel::WebWidget': 5,
  'Channel::Api': 6,
};

const normalizeProvider = value => (value || '').toString().toLowerCase();

export const isUnoapiInbox = inbox => {
  const provider = normalizeProvider(
    inbox?.provider ||
      inbox?.providerName ||
      inbox?.provider_name ||
      inbox?.channel?.provider
  );

  return ['unoapi', 'unoprovider'].includes(provider);
};

export const generateLabelForContactableInboxesList = ({
  name,
  email,
  channelType,
  phoneNumber,
  sourceId,
}) => {
  if (channelType === INBOX_TYPES.EMAIL) {
    return `${name} (${email})`;
  }
  if (
    channelType === INBOX_TYPES.TWILIO ||
    channelType === INBOX_TYPES.WHATSAPP
  ) {
    const identifier = phoneNumber || sourceId;
    return identifier ? `${name} (${identifier})` : name;
  }
  return name;
};

const transformInbox = ({
  name,
  id,
  email,
  channelType,
  phoneNumber,
  medium,
  ...rest
}) => ({
  id,
  icon: getInboxIconByType(channelType, medium, 'line'),
  label: generateLabelForContactableInboxesList({
    name,
    email,
    channelType,
    phoneNumber,
    sourceId: rest.sourceId,
  }),
  action: 'inbox',
  value: id,
  name,
  email,
  phoneNumber,
  channelType,
  medium,
  ...rest,
});

export const compareInboxes = (a, b) => {
  // Channels that have no priority defined should come at the end.
  const priorityA = CHANNEL_PRIORITY[a.channelType] || 999;
  const priorityB = CHANNEL_PRIORITY[b.channelType] || 999;

  if (priorityA !== priorityB) {
    return priorityA - priorityB;
  }

  const nameA = a.name || '';
  const nameB = b.name || '';
  return nameA.localeCompare(nameB);
};

export const buildContactableInboxesList = contactInboxes => {
  if (!contactInboxes) return [];

  // A mesma caixa pode vir repetida (vários contact_inboxes do contato);
  // sem deduplicar, uma caixa só pareceria várias e o "Via:" voltaria a
  // pedir escolha à toa.
  const seen = new Set();
  return contactInboxes
    .filter(inbox => {
      if (seen.has(inbox.id)) return false;
      seen.add(inbox.id);
      return true;
    })
    .map(transformInbox)
    .sort(compareInboxes);
};

// Caixa que entra já selecionada na Nova mensagem, sem perguntar "Via:":
// - só uma caixa alcançável para o contato; ou
// - só uma caixa na conta (mesmo que a lista do contato venha vazia ou
//   repetida), montando o sourceId a partir do telefone/e-mail do contato.
// Com várias caixas na conta retorna null e a tela pede a escolha.
export const resolveAutoSelectedInbox = ({
  contactableInboxes = [],
  accountInboxes = [],
  selectedContact = null,
} = {}) => {
  if (!selectedContact) return null;
  if (contactableInboxes.length === 1) return contactableInboxes[0];
  if (accountInboxes.length !== 1) return null;

  const [inbox] = accountInboxes;
  const match = contactableInboxes.find(item => item.id === inbox.id);
  if (match) return match;

  const channelType = inbox.channelType || inbox.channel_type || '';
  const phone = (selectedContact.phoneNumber || '').replace(/\D/g, '');
  const sourceId =
    channelType === INBOX_TYPES.EMAIL
      ? selectedContact.email || null
      : phone || null;
  if (!sourceId) return null;

  return transformInbox({
    id: inbox.id,
    name: inbox.name,
    email: inbox.email,
    channelType,
    phoneNumber: inbox.phoneNumber || inbox.phone_number,
    medium: inbox.medium,
    provider: inbox.provider || inbox.provider_name,
    sourceId,
  });
};

export const getCapitalizedNameFromEmail = email => {
  const name = email.match(/^([^@]*)@/)?.[1] || email.split('@')[0];
  return name.charAt(0).toUpperCase() + name.slice(1);
};

export const processContactableInboxes = inboxes => {
  return inboxes.map(inbox => ({
    ...inbox.inbox,
    sourceId: inbox.sourceId,
  }));
};

export const mergeInboxDetails = (inboxesData, inboxesList = []) => {
  if (!inboxesData || !inboxesData.length) {
    return [];
  }

  return inboxesData.map(inboxData => {
    const matchingInbox =
      inboxesList.find(inbox => inbox.id === inboxData.id) || {};
    return {
      ...camelcaseKeys(matchingInbox, { deep: true }),
      ...inboxData,
    };
  });
};

export const prepareAttachmentPayload = (
  attachedFiles,
  directUploadsEnabled
) => {
  const files = [];
  attachedFiles.forEach(attachment => {
    if (directUploadsEnabled) {
      files.push(attachment.blobSignedId);
    } else {
      files.push(attachment.resource.file);
    }
  });
  return files;
};

export const prepareNewMessagePayload = ({
  targetInbox,
  selectedContact,
  message,
  subject,
  ccEmails,
  bccEmails,
  currentUser,
  attachedFiles = [],
  directUploadsEnabled = false,
}) => {
  const payload = {
    inboxId: targetInbox.id,
    sourceId: targetInbox.sourceId,
    contactId: Number(selectedContact.id),
    message: { content: message },
    assigneeId: currentUser.id,
  };

  if (attachedFiles?.length) {
    payload.files = prepareAttachmentPayload(
      attachedFiles,
      directUploadsEnabled
    );
  }

  if (subject) {
    payload.mailSubject = subject;
  }

  if (ccEmails) {
    payload.message.cc_emails = ccEmails;
  }

  if (bccEmails) {
    payload.message.bcc_emails = bccEmails;
  }

  return payload;
};

export const prepareWhatsAppMessagePayload = ({
  targetInbox,
  selectedContact,
  message,
  templateParams,
  currentUser,
}) => {
  return {
    inboxId: targetInbox.id,
    sourceId: targetInbox.sourceId,
    contactId: selectedContact.id,
    message: { content: message, template_params: templateParams },
    assigneeId: currentUser.id,
  };
};

// API Calls
const MIN_SEARCH_LENGTH = 2;

export const createContactSearcher = () => {
  let controller = null;

  return async (
    query,
    { skipMinLength = false, reachableOnly = true } = {}
  ) => {
    const trimmed = typeof query === 'string' ? query.trim() : '';

    controller?.abort();

    if (!trimmed || (!skipMinLength && trimmed.length < MIN_SEARCH_LENGTH))
      return [];

    controller = new AbortController();
    const { signal } = controller;

    // Digitando número, busca primeiro só pelos dígitos: assim o final do
    // número (ex.: 1020) acha o contato enquanto digita, porque o telefone
    // guardado contém esses dígitos. Com '+' na frente não acharia, pois o
    // '+' só existe no começo do número guardado. Se nada achar e já é um
    // número completo, aí sim tenta com o '+' completado (e a outra leitura
    // com/sem o 55 do Brasil) antes de dizer "sem resultado".
    const queries = [trimmed];
    if (isPhoneLikeInput(trimmed)) {
      const digits = trimmed.replace(/\D/g, '');
      if (digits.length < MIN_SEARCH_LENGTH) return [];
      queries.length = 0;
      [
        digits,
        ...(digits.length >= 7
          ? [normalizePhoneNumberInput(trimmed), `+${digits}`, `+55${digits}`]
          : []),
      ].forEach(candidate => {
        if (!queries.includes(candidate)) queries.push(candidate);
      });
    }

    try {
      let filteredPayload = [];
      // eslint-disable-next-line no-restricted-syntax
      for (const query of queries) {
        // eslint-disable-next-line no-await-in-loop
        const {
          data: { payload },
        } = await ContactAPI.search(query, 1, 'name', '', { signal });

        const camelCasedPayload = camelcaseKeys(payload, { deep: true });
        filteredPayload = !reachableOnly
          ? camelCasedPayload || []
          : // Filter contacts that have at least one addressable identity.
            camelCasedPayload?.filter(
              contact => contact.phoneNumber || contact.email || contact.bsuid
            ) || [];
        if (filteredPayload.length) break;
      }
      return filteredPayload;
    } catch (error) {
      // Return null for aborted requests so callers can distinguish
      // "request was cancelled" from "no results found"
      if (error?.name === 'AbortError' || error?.name === 'CanceledError') {
        return null;
      }
      throw error;
    }
  };
};

// Backward compatibility for flows still importing `searchContacts`.
const defaultContactSearcher = createContactSearcher();

export const searchContacts = async ({ query }) => {
  const result = await defaultContactSearcher(query, { skipMinLength: true });
  return result || [];
};

export const createNewContact = async input => {
  // Aceita telefone com ou sem '+': grava sempre com um único '+'.
  const isPhone = isPhoneLikeInput(input);
  const phoneNumber = isPhone ? normalizePhoneNumberInput(input) : null;
  const payload = {
    name: isPhone
      ? phoneNumber.slice(1)
      : getCapitalizedNameFromEmail(input),
    ...(isPhone ? { phone_number: phoneNumber } : { email: input }),
  };

  const {
    data: {
      payload: { contact: newContact },
    },
  } = await ContactAPI.create(payload);

  return camelcaseKeys(newContact, { deep: true });
};

export const fetchContactableInboxes = async contactId => {
  const {
    data: { payload: inboxes = [] },
  } = await ContactAPI.getContactableInboxes(contactId);

  const convertInboxesToCamelKeys = camelcaseKeys(inboxes, { deep: true });

  return processContactableInboxes(convertInboxesToCamelKeys);
};
