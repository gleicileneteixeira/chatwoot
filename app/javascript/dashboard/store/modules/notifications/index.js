import { getters } from './getters';
import { actions } from './actions';
import { mutations } from './mutations';

const state = {
  meta: {
    count: 0,
    currentPage: 1,
    // null = ainda não carregou do servidor. Nascer em 0 fazia a bolinha
    // do ícone do app (celular) ser limpa ao abrir, antes da contagem
    // real chegar — sumia mesmo sem abrir conversa nenhuma.
    unreadCount: null,
    systemUnreadCount: 0,
  },
  records: {},
  uiFlags: {
    isFetching: false,
    isFetchingItem: false,
    isUpdating: false,
    isDeleting: false,
    isUpdatingUnreadCount: false,
    isAllNotificationsLoaded: false,
  },
  notificationFilters: {},
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
