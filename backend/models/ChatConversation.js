const mongoose = require('mongoose');

const messageSchema = new mongoose.Schema({
  role: {
    type: String,
    enum: ['user', 'assistant'],
    required: true
  },
  content: {
    type: String,
    required: true
  },
  // Solo respuestas del Coach: 'ai' (Gemini + RAG) o 'kb' (base de
  // conocimiento, sin IA) y las entradas de la base que se usaron.
  mode: {
    type: String,
    enum: ['ai', 'kb'],
  },
  sources: {
    type: [{ _id: false, id: String, title: String, category: String }],
    default: undefined,
  },
  timestamp: {
    type: Date,
    default: Date.now
  }
});

const chatConversationSchema = new mongoose.Schema({
  user: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'User',
    required: true,
    unique: true
  },
  messages: [messageSchema]
}, {
  timestamps: true
});

module.exports = mongoose.model('ChatConversation', chatConversationSchema);
