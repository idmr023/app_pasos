const mongoose = require('mongoose');

const segmentEffortSchema = new mongoose.Schema({
  segment: { type: mongoose.Schema.Types.ObjectId, ref: 'Segment', required: true },
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  sessionCode: { type: String, required: true },
  elapsedSec: { type: Number, required: true },
  date: { type: Date, default: Date.now },
}, { timestamps: true });

segmentEffortSchema.index({ segment: 1, elapsedSec: 1 });
segmentEffortSchema.index({ segment: 1, sessionCode: 1 }, { unique: true });
segmentEffortSchema.index({ user: 1, date: -1 });

module.exports = mongoose.model('SegmentEffort', segmentEffortSchema);
