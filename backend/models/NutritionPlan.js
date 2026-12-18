const mongoose = require('mongoose');

// Plan de comidas por tipo de día (Sprint 9): lo trae la IA con el prompt de
// la importación (parte "nutrition"). Uno por usuario. Ver docs/NUTRITION.md.
const mealSchema = new mongoose.Schema({
  kind: { type: String, default: '' },  // desayuno, almuerzo, pre, post…
  time: { type: String, default: '' },  // HH:MM
  text: { type: String, required: true },
  kcal: { type: Number, default: null },
  carbsG: { type: Number, default: null },
  proteinG: { type: Number, default: null },
  fatG: { type: Number, default: null },
}, { _id: false });

const nutritionPlanSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, unique: true },
  // rest | easy | hard | long | carbLoad | race → comidas
  days: {
    rest: [mealSchema], easy: [mealSchema], hard: [mealSchema],
    long: [mealSchema], carbLoad: [mealSchema], race: [mealSchema],
  },
  gel: { name: { type: String, default: '' }, carbsG: { type: Number, default: null } },
  notes: { type: String, default: '', maxlength: 500 },
  source: { type: String, enum: ['imported', 'manual', 'coach'], default: 'imported' },
  // source 'coach': lo planificó un coach de su grupo de entrenamiento.
  coach: { type: mongoose.Schema.Types.ObjectId, ref: 'User', default: null },
  group: { type: mongoose.Schema.Types.ObjectId, ref: 'TrainingGroup', default: null },
}, { timestamps: true });

module.exports = mongoose.model('NutritionPlan', nutritionPlanSchema);
module.exports.mealSchema = mealSchema;
