import { unref } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import { DirectUpload } from 'activestorage';
import { getMaxUploadSizeByChannel } from '@chatwoot/utils';
import {
  getDirectUploadUrl,
  setDirectUploadAuthHeaders,
} from 'dashboard/helper/directUploadsHelper';
import {
  checkFileSizeLimit,
  resolveMaximumFileUploadSize,
} from 'shared/helpers/FileHelper';
import { MAXIMUM_FILE_UPLOAD_SIZE } from 'shared/constants/messages';

/**
 * Composable for handling file uploads in conversations
 * @param {Object} options
 * @param {Object} options.inbox - Current inbox object (has channel_type, medium, etc.)
 * @param {Function} options.attachFile - Callback to handle file attachment
 * @param {boolean} options.isPrivateNote - Whether the upload is for a private note
 * @param {number} options.conversationId - Conversation to upload to when it
 *   is not the selected chat (e.g. Leads quick view)
 * @param {boolean} options.isUnoapiChannel - Unoapi uses the global limit
 */
export const useFileUpload = ({
  attachFile,
  inbox = null,
  isPrivateNote = false,
  conversationId = null,
  isUnoapiChannel = false,
}) => {
  const { t } = useI18n();

  const accountId = useMapGetter('getCurrentAccountId');
  const currentChat = useMapGetter('getSelectedChat');
  const globalConfig = useMapGetter('globalConfig/get');

  // Same size rules as the conversation screen (fileUploadMixin):
  // private notes use the installation limit, Unoapi the global one,
  // other channels the smaller of global and channel limits.
  const maxSizeFor = mime => {
    if (unref(isPrivateNote)) {
      return resolveMaximumFileUploadSize(
        globalConfig.value.maximumFileUploadSize
      );
    }

    const globalLimit =
      Number(globalConfig.value.maxFileUploadSizeInMb) ||
      MAXIMUM_FILE_UPLOAD_SIZE;

    const inboxValue = unref(inbox);
    if (unref(isUnoapiChannel) || !inboxValue?.channel_type) {
      return globalLimit;
    }

    const channelLimit = getMaxUploadSizeByChannel({
      channelType: inboxValue.channel_type,
      medium: inboxValue.medium,
      mime,
    });

    if (!channelLimit) {
      return globalLimit;
    }

    return Math.min(globalLimit, channelLimit);
  };

  const alertOverLimit = maxSizeMB =>
    useAlert(
      t('CONVERSATION.FILE_SIZE_LIMIT', {
        MAXIMUM_SUPPORTED_FILE_UPLOAD_SIZE: maxSizeMB,
      })
    );

  const handleDirectFileUpload = file => {
    if (!file) return Promise.resolve(false);

    const mime = file.file?.type || file.type;
    const maxSizeMB = maxSizeFor(mime);

    if (!checkFileSizeLimit(file, maxSizeMB)) {
      alertOverLimit(maxSizeMB);
      return Promise.resolve(false);
    }

    const upload = new DirectUpload(
      file.file,
      getDirectUploadUrl(
        `/api/v1/accounts/${accountId.value}/conversations/${conversationId || currentChat.value.id}/direct_uploads`
      ),
      {
        directUploadWillCreateBlobWithXHR: xhr => {
          setDirectUploadAuthHeaders(xhr);
        },
      }
    );

    return new Promise(resolve => {
      upload.create((error, blob) => {
        if (error) {
          useAlert(error);
          resolve(false);
          return;
        }
        resolve(attachFile({ file, blob }) !== false);
      });
    });
  };

  const handleIndirectFileUpload = file => {
    if (!file) return false;

    const mime = file.file?.type || file.type;
    const maxSizeMB = maxSizeFor(mime);

    if (!checkFileSizeLimit(file, maxSizeMB)) {
      alertOverLimit(maxSizeMB);
      return false;
    }

    return attachFile({ file }) !== false;
  };

  const onFileUpload = file => {
    if (globalConfig.value.directUploadsEnabled) {
      return handleDirectFileUpload(file);
    }
    return handleIndirectFileUpload(file);
  };

  return { onFileUpload };
};
