import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import FlowBuilder from './FlowBuilder.vue';
import FlowList from './Index.vue';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/flows'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'flows_list',
          component: FlowList,
          meta: {
            permissions: ['administrator'],
          },
        },
        {
          path: 'new',
          name: 'flows_new',
          component: FlowBuilder,
          meta: {
            permissions: ['administrator'],
            wide: true,
          },
        },
        {
          path: ':id/edit',
          name: 'flows_edit',
          component: FlowBuilder,
          meta: {
            permissions: ['administrator'],
            wide: true,
          },
        },
      ],
    },
  ],
};
