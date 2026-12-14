const mongoose = require('mongoose');
const { mealSchema } = require('./NutritionPlan');

// Lo comido y bebido en un día (Sprint 9). Uno por usuario y fecha local.
// `meals[].fromPlan` marca las que vienen del plan de comidas ("la comí").
const dayMealSchema = mealSchema.clone();
dayMealSchema.add({ fromPlan: { type: Boolean, default: false } });

const nutritionDaySchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  date: { type: String, required: true }, // YYYY-MM-DD local
  meals: [dayMealSchema],
  waterMl: { type: Number, default: 0, min: 0, max: 10000 },
  note: { type: String, default: '', maxlength: 200 },
}, { timestamps: true });

nutritionDaySchema.index({ user: 1, date: -1 }, { unique: true });

module.exports = mongoose.model('NutritionDay', nutritionDaySchema);
