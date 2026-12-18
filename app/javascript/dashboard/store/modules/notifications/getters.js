import { sortComparator } from './helpers';
import camelcaseKeys from 'camelcase-keys';

export const getters = {
  getNotifications($state) {
    return Object.values($state.records).sort((n1, n2) => n2.id - n1.id);
  },
  getFilteredNotifications: $state => filters => {
    const sortOrder = filters.sortOrder === 'desc' ? 'newest' : 'oldest';
    const sortedNotifications = Object.values($state.records).sort((n1, n2) =>
      sortComparator(n1, n2, sortOrder)
    );
    return sortedNotifications;
  },
  getFilteredNotificationsV4: $state => filters => {
    const sortOrder = filters.sortOrder === 'desc' ? 'newest' : 'oldest';
    // Na aba de notificações só fica o que ainda não foi visto. Ao abrir (ou
    // marcar como lida) a notificação some da lista na hora. O filtro "Lidas"
    // continua mostrando as já lidas, para rever.
    const visibleNotifications = Object.values($state.records).filter(
      notification => filters.type === 'read' || !notification.read_at
    );
    const sortedNotifications = visibleNotifications.sort((n1, n2) =>
      sortComparator(n1, n2, sortOrder)
    );
    return camelcaseKeys(sortedNotifications, { deep: true });
  },
  getNotificationById: $state => id => {
    return $state.records[id] || {};
  },
  getUIFlags($state) {
    return $state.uiFlags;
  },
  getNotification: $state => id => {
    const notification = $state.records[id];
    return notification || {};
  },
  getMeta: $state => {
    return $state.meta;
  },
  getNotificationFilters($state) {
    return $state.notificationFilters;
  },
  getHasUnreadNotifications: $state => {
    return $state.meta.unreadCount > 0;
  },
  getUnreadCount: $state => {
    return $state.meta.unreadCount;
  },
  getSystemUnreadCount: $state => $state.meta.systemUnreadCount || 0,
  // Sininhos (lateral e de cima): só notificações de conversa,
  // como antes. Avisos do sistema ficam separados na lista e
  // não entram em nenhuma contagem de sininho.
  getNonSystemUnreadCount: $state =>
    Math.max(0, ($state.meta.unreadCount || 0) - ($state.meta.systemUnreadCount || 0)),
};
