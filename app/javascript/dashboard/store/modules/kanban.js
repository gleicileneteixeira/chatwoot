import types from '../mutation-types';
import PipelinesAPI from '../../api/pipelines';
import PipelineAutomationsAPI from '../../api/pipelineAutomations';
import LeadScoringRulesAPI from '../../api/leadScoringRules';
import StagesAPI from '../../api/stages';
import DealsAPI from '../../api/deals';
import DealEventsAPI from '../../api/dealEvents';
import DealNotesAPI from '../../api/dealNotes';
import DealCustomFieldDefinitionsAPI from '../../api/dealCustomFieldDefinitions';
import ProductsAPI from '../../api/products';
import DealProductsAPI from '../../api/dealProducts';
import SchedulesAPI from '../../api/schedules';
import ScheduledMessagesAPI from '../../api/scheduledMessages';

// O store do kanban guarda listas diretas (pipelines, stages, deals...), não
// um objeto com `.records`. Os helpers de MutationHelpers esperam
// `state.records` e quebravam toda edição/exclusão na tela (o servidor
// salvava, mas a tela mostrava erro e só atualizava com F5).
const updateRecord = (list, record) => {
  const index = list.findIndex(item => item.id === record.id);
  if (index > -1) list[index] = record;
};

const removeRecord = (list, id) => list.filter(item => item.id !== id);

export const state = {
  pipelines: [],
  stages: [],
  deals: [],
  // Quadro paginado (15 por etapa): totais reais por etapa vindos do
  // servidor e o funil/filtros da carga atual, para rolar a coluna
  // buscar a página seguinte com o mesmo recorte.
  boardPipelineId: null,
  boardStageTotals: {},
  boardParams: {},
  boardLoadingStages: {},
  contactDeals: [],
  contactDealsContactId: null,
  dealEvents: [],
  dealNotes: [],
  customFieldDefinitions: [],
  pipelineAutomations: [],
  leadScoringRules: [],
  customerLtv: [],
  products: [],
  schedules: { deal_tasks: [], conversation_messages: [] },
  uiFlags: {
    isFetching: false,
    isFetchingBoard: false,
    isCreating: false,
    isUpdating: false,
    isDeleting: false,
  },
};

export const getters = {
  getUIFlags(_state) {
    return _state.uiFlags;
  },
  getPipelines(_state) {
    return [..._state.pipelines].sort((a, b) => a.position - b.position);
  },
  getPipelineById: _state => id => {
    return _state.pipelines.find(pipeline => pipeline.id === Number(id));
  },
  getStages: _state => pipelineId => {
    return _state.stages
      .filter(stage => stage.pipeline_id === Number(pipelineId))
      .sort((a, b) => a.position - b.position);
  },
  getStageById: _state => id => {
    return _state.stages.find(stage => stage.id === Number(id)) || {};
  },
  getDealsByStage: _state => stageId => {
    return _state.deals
      .filter(deal => deal.stage_id === Number(stageId))
      .sort((a, b) => a.position - b.position);
  },
  getBoardStageTotals(_state) {
    return _state.boardStageTotals;
  },
  getBoardLoadingStages(_state) {
    return _state.boardLoadingStages;
  },
  getDealById: _state => id => {
    return _state.deals.find(deal => deal.id === Number(id)) || {};
  },
  getContactDeals(_state) {
    return _state.contactDeals;
  },
  getDealEvents: _state => dealId => {
    return _state.dealEvents.filter(event => event.deal_id === Number(dealId));
  },
  getDealNotes: _state => dealId => {
    return _state.dealNotes.filter(note => note.deal_id === Number(dealId));
  },
  getCustomFieldDefinitions: _state => pipelineId => {
    return _state.customFieldDefinitions
      .filter(definition => definition.pipeline_id === Number(pipelineId))
      .sort((a, b) => a.position - b.position);
  },
  getPipelineAutomations: _state => pipelineId => {
    return _state.pipelineAutomations.filter(
      automation => automation.pipeline_id === Number(pipelineId)
    );
  },
  getLeadScoringRules: _state => pipelineId => {
    return _state.leadScoringRules
      .filter(rule => rule.pipeline_id === Number(pipelineId))
      .sort((a, b) => (a.position || 0) - (b.position || 0) || a.id - b.id);
  },
  getCustomerLtv(_state) {
    return _state.customerLtv;
  },
  getProducts(_state) {
    return _state.products;
  },
  getSchedules(_state) {
    return _state.schedules;
  },
};

// Só a última carga do quadro vale: trocar de funil/filtro rápido não
// pode deixar a resposta antiga sobrescrever a nova.
let boardRequestToken = 0;

export const actions = {
  getPipelines: async function getPipelines({ commit }) {
    commit(types.SET_KANBAN_UI_FLAG, { isFetching: true });
    try {
      const response = await PipelinesAPI.get();
      const pipelines = response.data.payload || [];
      commit(types.SET_KANBAN_PIPELINES, pipelines);
      commit(
        types.SET_KANBAN_STAGES,
        pipelines.flatMap(pipeline => pipeline.stages || [])
      );
      commit(
        types.SET_KANBAN_CUSTOM_FIELD_DEFINITIONS,
        pipelines.flatMap(
          pipeline => pipeline.custom_field_definitions || []
        )
      );
      commit(
        types.SET_KANBAN_PIPELINE_AUTOMATIONS,
        pipelines.flatMap(pipeline => pipeline.pipeline_automations || [])
      );
      commit(
        types.SET_KANBAN_LEAD_SCORING_RULES,
        pipelines.flatMap(pipeline => pipeline.lead_scoring_rules || [])
      );
      return pipelines;
    } catch (error) {
      // Ignore error
      return [];
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isFetching: false });
    }
  },

  // Primeira página do quadro: 15 por etapa + totais reais. Busca e
  // filtros vão para o servidor (params), então recarregar com filtro
  // continua paginado.
  getBoard: async function getBoard({ commit }, { pipelineId, params = {} }) {
    commit(types.SET_KANBAN_UI_FLAG, { isFetchingBoard: true });
    boardRequestToken += 1;
    const token = boardRequestToken;
    try {
      const response = await DealsAPI.getBoardPage(pipelineId, params);
      if (token !== boardRequestToken) return;
      commit(types.SET_KANBAN_BOARD_PAGE, {
        pipelineId,
        params,
        deals: response.data.payload || [],
        stageTotals: response.data.meta?.stage_totals || {},
      });
    } catch (error) {
      // Falha de carga não pode virar quadro zerado em silêncio:
      // quem chamou mostra o erro e os cards que já estavam na
      // tela ficam onde estão.
      throw error;
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isFetchingBoard: false });
    }
  },

  // Página seguinte de uma etapa (rolar a coluna / lista). O offset é
  // quantos cards da etapa já estão na tela.
  loadMoreStageDeals: async function loadMoreStageDeals(
    { commit, state: _state },
    stageId
  ) {
    if (_state.boardLoadingStages[stageId]) return;
    const loaded = _state.deals.filter(
      deal => deal.stage_id === Number(stageId)
    ).length;
    const total = _state.boardStageTotals[stageId]?.total ?? loaded;
    if (loaded >= total) return;
    commit(types.SET_KANBAN_BOARD_LOADING_STAGE, { stageId, loading: true });
    try {
      const response = await DealsAPI.getBoardPage(_state.boardPipelineId, {
        ..._state.boardParams,
        stage_id: stageId,
        offset: loaded,
      });
      commit(types.APPEND_KANBAN_BOARD_PAGE, {
        deals: response.data.payload || [],
        stageTotals: response.data.meta?.stage_totals || {},
      });
    } catch (error) {
      // Ignore error: rolar de novo tenta outra vez.
    } finally {
      commit(types.SET_KANBAN_BOARD_LOADING_STAGE, {
        stageId,
        loading: false,
      });
    }
  },

  getContactDeals: async function getContactDeals({ commit }, contactId) {
    try {
      const response = await DealsAPI.getByContact(contactId);
      const deals = response.data.payload || [];
      commit(types.SET_KANBAN_CONTACT_DEALS, { deals, contactId });
      return deals;
    } catch (error) {
      commit(types.SET_KANBAN_CONTACT_DEALS, { deals: [], contactId });
      return [];
    }
  },

  createPipeline: async function createPipeline({ commit }, pipelineObj) {
    commit(types.SET_KANBAN_UI_FLAG, { isCreating: true });
    try {
      const response = await PipelinesAPI.create(pipelineObj);
      commit(types.ADD_KANBAN_PIPELINE, response.data);
      (response.data.stages || []).forEach(stage =>
        commit(types.ADD_KANBAN_STAGE, stage)
      );
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isCreating: false });
    }
  },

  updatePipeline: async function updatePipeline(
    { commit },
    { id, ...pipelineObj }
  ) {
    commit(types.SET_KANBAN_UI_FLAG, { isUpdating: true });
    try {
      const response = await PipelinesAPI.update(id, pipelineObj);
      commit(types.EDIT_KANBAN_PIPELINE, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isUpdating: false });
    }
  },

  deletePipeline: async function deletePipeline({ commit }, id) {
    commit(types.SET_KANBAN_UI_FLAG, { isDeleting: true });
    try {
      await PipelinesAPI.delete(id);
      commit(types.DELETE_KANBAN_PIPELINE, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isDeleting: false });
    }
  },

  // Funil de repescagem: cria o funil com as etapas prontas. A regra que
  // leva os parados para lá é criada depois, na tela, se ela quiser.
  createRecapturePipeline: async function createRecapturePipeline({
    commit,
  }) {
    commit(types.SET_KANBAN_UI_FLAG, { isCreating: true });
    try {
      const response = await PipelinesAPI.createRecapture();
      commit(types.ADD_KANBAN_PIPELINE, response.data);
      (response.data.stages || []).forEach(stage =>
        commit(types.ADD_KANBAN_STAGE, stage)
      );
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isCreating: false });
    }
  },

  createPipelineAutomation: async function createPipelineAutomation(
    { commit },
    { pipelineId, ...automationObj }
  ) {
    try {
      const response = await PipelineAutomationsAPI.create(
        pipelineId,
        automationObj
      );
      commit(types.ADD_KANBAN_PIPELINE_AUTOMATION, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  updatePipelineAutomation: async function updatePipelineAutomation(
    { commit },
    { pipelineId, id, ...automationObj }
  ) {
    try {
      const response = await PipelineAutomationsAPI.update(
        pipelineId,
        id,
        automationObj
      );
      commit(types.EDIT_KANBAN_PIPELINE_AUTOMATION, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  deletePipelineAutomation: async function deletePipelineAutomation(
    { commit },
    { pipelineId, id }
  ) {
    try {
      await PipelineAutomationsAPI.delete(pipelineId, id);
      commit(types.DELETE_KANBAN_PIPELINE_AUTOMATION, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  createLeadScoringRule: async function createLeadScoringRule(
    { commit },
    { pipelineId, ...ruleObj }
  ) {
    try {
      const response = await LeadScoringRulesAPI.create(pipelineId, ruleObj);
      commit(types.ADD_KANBAN_LEAD_SCORING_RULE, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  updateLeadScoringRule: async function updateLeadScoringRule(
    { commit },
    { pipelineId, id, ...ruleObj }
  ) {
    try {
      const response = await LeadScoringRulesAPI.update(
        pipelineId,
        id,
        ruleObj
      );
      commit(types.EDIT_KANBAN_LEAD_SCORING_RULE, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  deleteLeadScoringRule: async function deleteLeadScoringRule(
    { commit },
    { pipelineId, id }
  ) {
    try {
      await LeadScoringRulesAPI.delete(pipelineId, id);
      commit(types.DELETE_KANBAN_LEAD_SCORING_RULE, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  getCustomerLtv: async function getCustomerLtv({ commit }) {
    try {
      const response = await DealsAPI.getLtv();
      commit(types.SET_KANBAN_CUSTOMER_LTV, response.data.payload || []);
      return response.data.payload || [];
    } catch (error) {
      // Ignore error
      return [];
    }
  },

  getProducts: async function getProducts(
    { commit, state: _state },
    { force = false } = {}
  ) {
    // Já carregado nesta sessão: as mutações mantêm a lista atualizada,
    // buscar de novo a cada tela/modal é pedido à toa no servidor. A exceção
    // é vincular/desvincular produto, que muda o estoque no servidor.
    if (!force && _state.products.length > 0) return _state.products;
    try {
      const response = await ProductsAPI.get();
      commit(types.SET_KANBAN_PRODUCTS, response.data || []);
      return response.data || [];
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  createProduct: async function createProduct({ commit }, productObj) {
    try {
      const response = await ProductsAPI.create(productObj);
      commit(types.ADD_KANBAN_PRODUCT, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  updateProduct: async function updateProduct({ commit }, { id, ...productObj }) {
    try {
      const response = await ProductsAPI.update(id, productObj);
      commit(types.EDIT_KANBAN_PRODUCT, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  deleteProduct: async function deleteProduct({ commit }, id) {
    try {
      await ProductsAPI.delete(id);
      commit(types.DELETE_KANBAN_PRODUCT, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  // Vincula um produto ao negócio; o servidor devolve o negócio atualizado
  // (com os produtos e o valor já sincronizado quando o modo é soma).
  addDealProduct: async function addDealProduct(
    { commit, dispatch },
    { dealId, ...dealProductObj }
  ) {
    try {
      const response = await DealProductsAPI.create(dealId, dealProductObj);
      commit(types.EDIT_KANBAN_DEAL, response.data);
      // O vínculo baixou o estoque no servidor; recarrega o catálogo para o
      // selo/quantidade não ficarem velhos na tela.
      dispatch('getProducts', { force: true }).catch(() => {});
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  removeDealProduct: async function removeDealProduct(
    { commit, dispatch },
    { dealId, id }
  ) {
    try {
      const response = await DealProductsAPI.delete(dealId, id);
      commit(types.EDIT_KANBAN_DEAL, response.data);
      // Desvincular devolveu o estoque no servidor; idem recarregar.
      dispatch('getProducts', { force: true }).catch(() => {});
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  createCustomFieldDefinition: async function createCustomFieldDefinition(
    { commit },
    definitionObj
  ) {
    try {
      const response =
        await DealCustomFieldDefinitionsAPI.create(definitionObj);
      commit(types.ADD_KANBAN_CUSTOM_FIELD_DEFINITION, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  updateCustomFieldDefinition: async function updateCustomFieldDefinition(
    { commit },
    { id, ...definitionObj }
  ) {
    try {
      const response = await DealCustomFieldDefinitionsAPI.update(
        id,
        definitionObj
      );
      commit(types.EDIT_KANBAN_CUSTOM_FIELD_DEFINITION, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  deleteCustomFieldDefinition: async function deleteCustomFieldDefinition(
    { commit },
    id
  ) {
    try {
      await DealCustomFieldDefinitionsAPI.delete(id);
      commit(types.DELETE_KANBAN_CUSTOM_FIELD_DEFINITION, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  createStage: async function createStage({ commit }, stageObj) {
    commit(types.SET_KANBAN_UI_FLAG, { isCreating: true });
    try {
      const response = await StagesAPI.create(stageObj);
      commit(types.ADD_KANBAN_STAGE, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isCreating: false });
    }
  },

  updateStage: async function updateStage({ commit }, { id, ...stageObj }) {
    commit(types.SET_KANBAN_UI_FLAG, { isUpdating: true });
    try {
      const response = await StagesAPI.update(id, stageObj);
      commit(types.EDIT_KANBAN_STAGE, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isUpdating: false });
    }
  },

  deleteStage: async function deleteStage({ commit }, id) {
    commit(types.SET_KANBAN_UI_FLAG, { isDeleting: true });
    try {
      await StagesAPI.delete(id);
      commit(types.DELETE_KANBAN_STAGE, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isDeleting: false });
    }
  },

  // Disparo em massa para a coluna inteira: a resposta traz quantos
  // negócios abertos com conversa vão receber a mensagem.
  sendStageBulkMessage: async function sendStageBulkMessage(
    _context,
    { id, message }
  ) {
    try {
      const response = await StagesAPI.bulkMessage(id, message);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  createDeal: async function createDeal({ commit }, dealObj) {
    commit(types.SET_KANBAN_UI_FLAG, { isCreating: true });
    try {
      const response = await DealsAPI.create(dealObj);
      commit(types.ADD_KANBAN_DEAL, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isCreating: false });
    }
  },

  updateDeal: async function updateDeal({ commit }, { id, ...dealObj }) {
    commit(types.SET_KANBAN_UI_FLAG, { isUpdating: true });
    try {
      const response = await DealsAPI.update(id, dealObj);
      commit(types.EDIT_KANBAN_DEAL, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isUpdating: false });
    }
  },

  // Recarrega um negócio do servidor para atualizar o indicador da próxima
  // tarefa no card (o next_event muda ao criar/concluir uma tarefa).
  refreshDeal: async function refreshDeal({ commit }, id) {
    try {
      const response = await DealsAPI.show(id);
      commit(types.EDIT_KANBAN_DEAL, response.data);
      return response.data;
    } catch (error) {
      // Ignore error
      return null;
    }
  },

  moveDeal: async function moveDeal(
    { commit },
    { id, stageId, position }
  ) {
    try {
      const response = await DealsAPI.update(id, {
        stage_id: stageId,
        position,
      });
      commit(types.EDIT_KANBAN_DEAL, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  markDealAsWon: async function markDealAsWon({ commit }, id) {
    try {
      const response = await DealsAPI.markAsWon(id);
      commit(types.EDIT_KANBAN_DEAL, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  markDealAsLost: async function markDealAsLost(
    { commit },
    { id, lostReason }
  ) {
    try {
      const response = await DealsAPI.markAsLost(id, lostReason);
      commit(types.EDIT_KANBAN_DEAL, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  deleteDeal: async function deleteDeal({ commit }, id) {
    commit(types.SET_KANBAN_UI_FLAG, { isDeleting: true });
    try {
      await DealsAPI.delete(id);
      commit(types.DELETE_KANBAN_DEAL, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isDeleting: false });
    }
  },

  getDealEvents: async function getDealEvents({ commit }, dealId) {
    try {
      const response = await DealEventsAPI.get(dealId);
      commit(types.SET_KANBAN_DEAL_EVENTS, response.data.payload || []);
      return response.data.payload || [];
    } catch (error) {
      // Ignore error
      return [];
    }
  },

  createDealEvent: async function createDealEvent(
    { commit },
    { dealId, ...eventObj }
  ) {
    try {
      const response = await DealEventsAPI.create(dealId, eventObj);
      commit(types.ADD_KANBAN_DEAL_EVENT, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  updateDealEvent: async function updateDealEvent(
    { commit },
    { dealId, id, ...eventObj }
  ) {
    try {
      const response = await DealEventsAPI.update(dealId, id, eventObj);
      commit(types.EDIT_KANBAN_DEAL_EVENT, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  deleteDealEvent: async function deleteDealEvent(
    { commit },
    { dealId, id }
  ) {
    try {
      await DealEventsAPI.delete(dealId, id);
      commit(types.DELETE_KANBAN_DEAL_EVENT, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  getDealNotes: async function getDealNotes({ commit }, dealId) {
    try {
      const response = await DealNotesAPI.get(dealId);
      commit(types.SET_KANBAN_DEAL_NOTES, response.data.payload || []);
      return response.data.payload || [];
    } catch (error) {
      // Ignore error
      return [];
    }
  },

  createDealNote: async function createDealNote(
    { commit },
    { dealId, ...noteObj }
  ) {
    try {
      const response = await DealNotesAPI.create(dealId, noteObj);
      commit(types.ADD_KANBAN_DEAL_NOTE, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  updateDealNote: async function updateDealNote(
    { commit },
    { dealId, id, ...noteObj }
  ) {
    try {
      const response = await DealNotesAPI.update(dealId, id, noteObj);
      commit(types.EDIT_KANBAN_DEAL_NOTE, response.data);
      return response.data;
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  deleteDealNote: async function deleteDealNote({ commit }, { dealId, id }) {
    try {
      await DealNotesAPI.delete(dealId, id);
      commit(types.DELETE_KANBAN_DEAL_NOTE, id);
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },

  getSchedules: async function getSchedules({ commit }, params = {}) {
    commit(types.SET_KANBAN_UI_FLAG, { isFetching: true });
    try {
      const response = await SchedulesAPI.get(params);
      const schedules = response.data || {
        deal_tasks: [],
        conversation_messages: [],
      };
      commit(types.SET_KANBAN_SCHEDULES, schedules);
      return schedules;
    } catch (error) {
      // Ignore error
      return { deal_tasks: [], conversation_messages: [] };
    } finally {
      commit(types.SET_KANBAN_UI_FLAG, { isFetching: false });
    }
  },

  cancelScheduledMessage: async function cancelScheduledMessage(
    { commit, state: _state },
    { id, params = {} }
  ) {
    try {
      await ScheduledMessagesAPI.cancel(id);
      // Atualiza só o item cancelado, sem recarregar a lista inteira.
      const messages = _state.schedules.conversation_messages || [];
      commit(types.SET_KANBAN_SCHEDULES, {
        ..._state.schedules,
        conversation_messages:
          params.status === 'pending'
            ? messages.filter(message => message.id !== id)
            : messages.map(message =>
                message.id === id
                  ? { ...message, status: 'cancelled' }
                  : message
              ),
      });
    } catch (error) {
      throw new Error(error?.response?.data?.message);
    }
  },
};

// Ajusta o total real da etapa quando um card entra/sai/muda de valor
// na tela, sem recarregar o quadro. Só vale para o funil carregado.
const adjustStageTotal = (_state, deal, deltaTotal, deltaAmount) => {
  if (!deal || deal.pipeline_id !== _state.boardPipelineId) return;
  const current = _state.boardStageTotals[deal.stage_id] || {
    total: 0,
    amount_in_cents: 0,
  };
  _state.boardStageTotals = {
    ..._state.boardStageTotals,
    [deal.stage_id]: {
      total: Math.max(0, current.total + deltaTotal),
      amount_in_cents: current.amount_in_cents + deltaAmount,
    },
  };
};

export const mutations = {
  [types.SET_KANBAN_UI_FLAG](_state, data) {
    _state.uiFlags = {
      ..._state.uiFlags,
      ...data,
    };
  },
  [types.SET_KANBAN_PIPELINES](_state, pipelines) {
    _state.pipelines = pipelines;
  },
  [types.ADD_KANBAN_PIPELINE](_state, pipeline) {
    _state.pipelines.push(pipeline);
  },
  [types.EDIT_KANBAN_PIPELINE](_state, pipeline) {
    updateRecord(_state.pipelines, pipeline);
  },
  [types.DELETE_KANBAN_PIPELINE](_state, pipelineId) {
    _state.pipelines = removeRecord(_state.pipelines, pipelineId);
  },
  [types.SET_KANBAN_STAGES](_state, stages) {
    _state.stages = stages;
  },
  [types.ADD_KANBAN_STAGE](_state, stage) {
    _state.stages.push(stage);
  },
  [types.EDIT_KANBAN_STAGE](_state, stage) {
    updateRecord(_state.stages, stage);
  },
  [types.DELETE_KANBAN_STAGE](_state, stageId) {
    _state.stages = removeRecord(_state.stages, stageId);
  },
  [types.SET_KANBAN_DEALS](_state, deals) {
    _state.deals = deals;
    if (deals.length === 0) _state.boardStageTotals = {};
  },
  [types.SET_KANBAN_BOARD_PAGE](_state, { pipelineId, params, deals, stageTotals }) {
    _state.boardPipelineId = Number(pipelineId);
    _state.boardParams = params || {};
    _state.deals = deals;
    _state.boardStageTotals = stageTotals || {};
    _state.boardLoadingStages = {};
  },
  [types.APPEND_KANBAN_BOARD_PAGE](_state, { deals, stageTotals }) {
    const known = new Set(_state.deals.map(deal => deal.id));
    deals.forEach(deal => {
      if (!known.has(deal.id)) _state.deals.push(deal);
    });
    if (stageTotals && Object.keys(stageTotals).length) {
      _state.boardStageTotals = stageTotals;
    }
  },
  [types.SET_KANBAN_BOARD_LOADING_STAGE](_state, { stageId, loading }) {
    _state.boardLoadingStages = {
      ..._state.boardLoadingStages,
      [stageId]: loading,
    };
  },
  [types.SET_KANBAN_CONTACT_DEALS](_state, payload) {
    const deals = Array.isArray(payload) ? payload : payload.deals;
    _state.contactDeals = deals || [];
    _state.contactDealsContactId = Array.isArray(payload)
      ? null
      : Number(payload.contactId) || null;
  },
  // As mutações atualizam o quadro E o painel Negócios da conversa,
  // para nenhuma ação precisar recarregar lista inteira depois.
  [types.ADD_KANBAN_DEAL](_state, deal) {
    _state.deals.push(deal);
    adjustStageTotal(_state, deal, 1, deal.amount_in_cents || 0);
    if (
      _state.contactDealsContactId &&
      deal.contact_id === _state.contactDealsContactId &&
      !_state.contactDeals.some(item => item.id === deal.id)
    ) {
      _state.contactDeals.push(deal);
    }
  },
  [types.EDIT_KANBAN_DEAL](_state, deal) {
    const previous = _state.deals.find(item => item.id === deal.id);
    if (previous) {
      // Mudou de etapa (arraste/regra da fila): total sai de uma
      // coluna e entra na outra; só valor: ajusta a soma.
      if (previous.stage_id !== deal.stage_id) {
        adjustStageTotal(_state, previous, -1, -(previous.amount_in_cents || 0));
        adjustStageTotal(_state, deal, 1, deal.amount_in_cents || 0);
      } else if ((previous.amount_in_cents || 0) !== (deal.amount_in_cents || 0)) {
        adjustStageTotal(
          _state,
          deal,
          0,
          (deal.amount_in_cents || 0) - (previous.amount_in_cents || 0)
        );
      }
      updateRecord(_state.deals, deal);
    } else {
      _state.deals.push(deal);
      adjustStageTotal(_state, deal, 1, deal.amount_in_cents || 0);
    }
    if (_state.contactDeals.some(item => item.id === deal.id)) {
      updateRecord(_state.contactDeals, deal);
    } else if (
      _state.contactDealsContactId &&
      deal.contact_id === _state.contactDealsContactId
    ) {
      _state.contactDeals.push(deal);
    }
  },
  [types.DELETE_KANBAN_DEAL](_state, dealId) {
    const previous = _state.deals.find(item => item.id === dealId);
    if (previous) {
      adjustStageTotal(_state, previous, -1, -(previous.amount_in_cents || 0));
    }
    _state.deals = removeRecord(_state.deals, dealId);
    _state.contactDeals = removeRecord(_state.contactDeals, dealId);
  },
  [types.SET_KANBAN_DEAL_EVENTS](_state, events) {
    _state.dealEvents = events;
  },
  [types.ADD_KANBAN_DEAL_EVENT](_state, event) {
    _state.dealEvents.push(event);
  },
  [types.EDIT_KANBAN_DEAL_EVENT](_state, event) {
    updateRecord(_state.dealEvents, event);
    _state.schedules = {
      ..._state.schedules,
      deal_tasks: (_state.schedules.deal_tasks || []).map(task =>
        task.id === event.id ? { ...task, ...event, deal: task.deal } : task
      ),
    };
  },
  [types.DELETE_KANBAN_DEAL_EVENT](_state, eventId) {
    _state.dealEvents = removeRecord(_state.dealEvents, eventId);
    _state.schedules = {
      ..._state.schedules,
      deal_tasks: (_state.schedules.deal_tasks || []).filter(
        task => task.id !== eventId
      ),
    };
  },
  [types.SET_KANBAN_DEAL_NOTES](_state, notes) {
    _state.dealNotes = notes;
  },
  [types.ADD_KANBAN_DEAL_NOTE](_state, note) {
    _state.dealNotes.push(note);
  },
  [types.EDIT_KANBAN_DEAL_NOTE](_state, note) {
    updateRecord(_state.dealNotes, note);
  },
  [types.DELETE_KANBAN_DEAL_NOTE](_state, noteId) {
    _state.dealNotes = removeRecord(_state.dealNotes, noteId);
  },
  [types.SET_KANBAN_CUSTOM_FIELD_DEFINITIONS](_state, definitions) {
    _state.customFieldDefinitions = definitions;
  },
  [types.ADD_KANBAN_CUSTOM_FIELD_DEFINITION](_state, definition) {
    _state.customFieldDefinitions.push(definition);
  },
  [types.EDIT_KANBAN_CUSTOM_FIELD_DEFINITION](_state, definition) {
    updateRecord(_state.customFieldDefinitions, definition);
  },
  [types.DELETE_KANBAN_CUSTOM_FIELD_DEFINITION](_state, definitionId) {
    _state.customFieldDefinitions = removeRecord(
      _state.customFieldDefinitions,
      definitionId
    );
  },
  [types.SET_KANBAN_PIPELINE_AUTOMATIONS](_state, automations) {
    _state.pipelineAutomations = automations;
  },
  [types.ADD_KANBAN_PIPELINE_AUTOMATION](_state, automation) {
    _state.pipelineAutomations.push(automation);
  },
  [types.EDIT_KANBAN_PIPELINE_AUTOMATION](_state, automation) {
    updateRecord(_state.pipelineAutomations, automation);
  },
  [types.DELETE_KANBAN_PIPELINE_AUTOMATION](_state, automationId) {
    _state.pipelineAutomations = removeRecord(
      _state.pipelineAutomations,
      automationId
    );
  },
  [types.SET_KANBAN_LEAD_SCORING_RULES](_state, rules) {
    _state.leadScoringRules = rules;
  },
  [types.ADD_KANBAN_LEAD_SCORING_RULE](_state, rule) {
    _state.leadScoringRules.push(rule);
  },
  [types.EDIT_KANBAN_LEAD_SCORING_RULE](_state, rule) {
    updateRecord(_state.leadScoringRules, rule);
  },
  [types.DELETE_KANBAN_LEAD_SCORING_RULE](_state, ruleId) {
    _state.leadScoringRules = removeRecord(_state.leadScoringRules, ruleId);
  },
  [types.SET_KANBAN_CUSTOMER_LTV](_state, rows) {
    _state.customerLtv = rows;
  },
  [types.SET_KANBAN_PRODUCTS](_state, products) {
    _state.products = products;
  },
  [types.ADD_KANBAN_PRODUCT](_state, product) {
    _state.products.push(product);
  },
  [types.EDIT_KANBAN_PRODUCT](_state, product) {
    updateRecord(_state.products, product);
  },
  [types.DELETE_KANBAN_PRODUCT](_state, productId) {
    _state.products = removeRecord(_state.products, productId);
  },
  [types.SET_KANBAN_SCHEDULES](_state, schedules) {
    _state.schedules = schedules;
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
