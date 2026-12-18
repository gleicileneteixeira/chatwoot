import { parsePhoneNumber, isValidPhoneNumber } from 'libphonenumber-js';
import { email } from '@vuelidate/validators';

export const MODE = {
  SINGLE: 'single',
  MULTIPLE: 'multiple',
};

export const INPUT_TYPES = {
  EMAIL: 'email',
  TEL: 'tel',
  TEXT: 'text',
};

// Telefone pode ser digitado/colado com ou sem o '+': o sistema completa
// um único '+' (nunca '++') e tira espaços, parênteses e traços.
// Número brasileiro local (DDD + 8/9 dígitos, sem o 55) ganha o +55.
export const isPhoneLikeInput = value =>
  typeof value === 'string' && /^\+*[\d\s().-]+$/.test(value.trim());

export const normalizePhoneNumberInput = value => {
  if (typeof value !== 'string') return value;
  const trimmed = value.trim();
  if (!isPhoneLikeInput(trimmed)) return trimmed;

  const digits = trimmed.replace(/\D/g, '');
  if (!digits) return '+';
  if (trimmed.startsWith('+')) return `+${digits}`;

  const isBrazilianLocal =
    (digits.length === 10 || digits.length === 11) &&
    !digits.startsWith('55') &&
    /^[1-9][1-9]/.test(digits) &&
    (digits.length === 10 ? /^[2-5]/.test(digits[2]) : digits[2] === '9');
  return isBrazilianLocal ? `+55${digits}` : `+${digits}`;
};

export const validatePhoneNumber = value => {
  if (!value) return true;
  try {
    return isValidPhoneNumber(normalizePhoneNumberInput(value));
  } catch (error) {
    return false;
  }
};

export const formatPhoneNumber = value => {
  try {
    const phoneNumber = parsePhoneNumber(normalizePhoneNumberInput(value));
    return {
      isValid: phoneNumber?.isValid() || false,
      formattedValue: phoneNumber?.formatInternational() || value,
    };
  } catch (error) {
    return { isValid: false, formattedValue: value };
  }
};

export const getValidationRules = type => ({
  newTag: {
    ...(type === INPUT_TYPES.EMAIL ? { email } : {}),
    ...(type === INPUT_TYPES.TEL ? { isValidPhone: validatePhoneNumber } : {}),
  },
});

export const checkTagTypeValidity = (type, value, v$) => {
  if (type === INPUT_TYPES.TEL) {
    // Ainda digitando (poucos dígitos): não pinta de vermelho.
    const digits = (value || '').replace(/\D/g, '');
    if (digits.length < 8) return false;
    return !validatePhoneNumber(value);
  }
  return v$.$invalid;
};

export const validateAndFormatNewTag = (
  trimmedNewTag,
  type,
  isNewTagInValidType
) => {
  let isValid = true;
  let formattedValue = trimmedNewTag;

  if (type === INPUT_TYPES.EMAIL) {
    isValid = !isNewTagInValidType;
  } else if (type === INPUT_TYPES.TEL) {
    const { isValid: phoneValid, formattedValue: phoneFormatted } =
      formatPhoneNumber(trimmedNewTag);
    isValid = phoneValid;
    formattedValue = phoneFormatted;
  }

  return { isValid, formattedValue };
};

export const createNewTagMenuItem = (formattedValue, trimmedNewTag, type) => {
  const normalizedValue =
    type === INPUT_TYPES.TEL
      ? normalizePhoneNumberInput(trimmedNewTag)
      : trimmedNewTag;
  return {
    label: formattedValue,
    value: normalizedValue,
    ...(type === INPUT_TYPES.EMAIL ? { email: trimmedNewTag } : {}),
    ...(type === INPUT_TYPES.TEL ? { phoneNumber: normalizedValue } : {}),
    thumbnail: { name: formattedValue, src: '' },
    action: 'create',
  };
};

export const buildTagMenuItems = ({
  mode,
  tags,
  menuItems,
  newTag,
  isLoading,
  type,
  isNewTagInValidType,
  allowCreate = true,
  skipLabelDedup = false,
}) => {
  if (mode === MODE.SINGLE && tags.length >= 1) return [];

  const availableMenuItems = skipLabelDedup
    ? menuItems
    : menuItems.filter(item => !tags.includes(item.label));

  // Show typed value as suggestion only if:
  // 1. There's a value being typed
  // 2. The value isn't already in the tags
  // 3. Validation passes (email/phone) and There are no menu items available
  // 4. allowCreate is enabled
  const trimmedNewTag = newTag?.trim();
  const shouldShowCreateSuggestion =
    allowCreate &&
    trimmedNewTag &&
    !tags.includes(trimmedNewTag) &&
    !isLoading &&
    !availableMenuItems.length;

  if (shouldShowCreateSuggestion) {
    const { isValid, formattedValue } = validateAndFormatNewTag(
      trimmedNewTag,
      type,
      isNewTagInValidType
    );

    if (isValid) {
      return [createNewTagMenuItem(formattedValue, trimmedNewTag, type)];
    }
  }

  return availableMenuItems;
};

export const canAddTag = (mode, tagsLength) =>
  !(mode === MODE.SINGLE && tagsLength >= 1);

export const findMatchingMenuItem = (menuItems, value) =>
  menuItems.find(
    item =>
      item.email === value ||
      (item.phoneNumber &&
        normalizePhoneNumberInput(item.phoneNumber) ===
          normalizePhoneNumberInput(value))
  );
