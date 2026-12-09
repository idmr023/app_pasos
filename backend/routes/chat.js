const express = require('express');
const auth = require('../middleware/auth');
const ChatConversation = require('../models/ChatConversation');
const { getCoachResponse, CoachUnavailableError } = require('../services/chatService');
const { DEFAULT_SUGGESTIONS } = require('../services/knowledgeBase');

const router = express.Router();

const MAX_MESSAGES = 50;

router.post('/', auth, async (req, res) => {
  try {
    const { message } = req.body;
    if (!message || message.trim().length === 0) {
      return res.status(400).json({ error: 'El mensaje no puede estar vacío' });
    }
    if (typeof message !== 'string' || message.trim().length > 2000) {
      return res.status(400).json({ error: 'El mensaje no puede superar los 2000 caracteres' });
    }

    let conversation = await ChatConversation.findOne({ user: req.user._id });
    if (!conversation) {
      conversation = new ChatConversation({
        user: req.user._id,
        messages: [],
      });
    }

    conversation.messages.push({
      role: 'user',
      content: message.trim(),
      timestamp: new Date(),
    });

    const messagesForApi = conversation.messages.map(m => ({
      role: m.role,
      content: m.content,
    }));

    // `offline: true` = el usuario eligió "modo sin IA" (solo base de conocimiento).
    const result = await getCoachResponse(req.user, messagesForApi, {
      offline: req.body.offline === true,
    });
    const { reply } = result;

    conversation.messages.push({
      role: 'assistant',
      content: reply,
      mode: result.mode,
      sources: result.sources,
      timestamp: new Date(),
    });

    if (conversation.messages.length > MAX_MESSAGES) {
      conversation.messages = conversation.messages.slice(-MAX_MESSAGES);
    }

    await conversation.save();

    res.json({
      reply,
      mode: result.mode, // 'ai' | 'kb'
      sources: result.sources || [],
      suggestions: result.suggestions || [],
      notice: result.notice || null,
      messageCount: conversation.messages.length,
    });
  } catch (error) {
    console.error('Chat error:', error.message);
    if (error instanceof CoachUnavailableError) {
      return res.status(503).json({ error: error.message });
    }
    res.status(500).json({ error: 'Error al procesar el mensaje' });
  }
});

// Preguntas sugeridas para empezar (chips en la app).
router.get('/suggestions', auth, (req, res) => {
  res.json({ suggestions: DEFAULT_SUGGESTIONS });
});

router.get('/history', auth, async (req, res) => {
  try {
    const conversation = await ChatConversation.findOne({ user: req.user._id });
    if (!conversation) {
      return res.json({ messages: [] });
    }
    res.json({ messages: conversation.messages });
  } catch (error) {
    res.status(500).json({ error: 'Error al obtener historial' });
  }
});

router.delete('/history', auth, async (req, res) => {
  try {
    await ChatConversation.findOneAndDelete({ user: req.user._id });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: 'Error al borrar historial' });
  }
});

module.exports = router;
