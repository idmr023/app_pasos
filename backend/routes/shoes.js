const express = require('express');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const Shoe = require('../models/Shoe');

// Kilometraje de zapatillas. Cada carrera suma km a la zapatilla activa
// (services/runPostProcess.js). Ver docs/RUN_FEATURES.md.

const router = express.Router();
const MAX_SHOES = 20;

function shoeStatus(s) {
  const total = (s.initialKm || 0) + (s.km || 0);
  return total >= s.limitKm ? 'replace' : total >= s.warnKm ? 'warn' : 'ok';
}

function view(s) {
  const totalKm = Math.round(((s.initialKm || 0) + (s.km || 0)) * 10) / 10;
  return {
    _id: s._id, name: s.name, brand: s.brand, initialKm: s.initialKm, km: s.km, runs: s.runs,
    totalKm, warnKm: s.warnKm, limitKm: s.limitKm, active: s.active, retired: s.retired,
    status: shoeStatus(s),
    percent: Math.min(100, Math.round((totalKm / s.limitKm) * 100)),
    createdAt: s.createdAt,
  };
}

function cleanBody(body = {}) {
  const out = {};
  if (typeof body.name === 'string') out.name = body.name.trim().slice(0, 60);
  if (typeof body.brand === 'string') out.brand = body.brand.trim().slice(0, 40);
  const num = (v, min, max) => (Number.isFinite(Number(v)) ? Math.min(max, Math.max(min, Number(v))) : undefined);
  const initialKm = num(body.initialKm, 0, 5000);
  const warnKm = num(body.warnKm, 50, 3000);
  const limitKm = num(body.limitKm, 100, 3000);
  if (initialKm !== undefined) out.initialKm = initialKm;
  if (warnKm !== undefined) out.warnKm = warnKm;
  if (limitKm !== undefined) out.limitKm = limitKm;
  if (typeof body.retired === 'boolean') out.retired = body.retired;
  return out;
}

async function setActive(userId, shoeId) {
  await Shoe.updateMany({ user: userId, _id: { $ne: shoeId } }, { active: false });
  await Shoe.updateOne({ _id: shoeId, user: userId }, { active: true, retired: false });
}

router.get('/', auth, async (req, res) => {
  try {
    const shoes = await Shoe.find({ user: req.user._id }).sort({ retired: 1, active: -1, createdAt: -1 }).lean();
    res.json({ success: true, shoes: shoes.map(view) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

router.post('/', auth, async (req, res) => {
  try {
    const data = cleanBody(req.body);
    if (!data.name) return res.status(400).json({ error: 'Ponle un nombre a la zapatilla' });
    if ((await Shoe.countDocuments({ user: req.user._id })) >= MAX_SHOES) {
      return res.status(400).json({ error: `Máximo ${MAX_SHOES} zapatillas` });
    }
    if ((data.warnKm || 600) >= (data.limitKm || 800)) data.warnKm = Math.round((data.limitKm || 800) * 0.75);
    const hasActive = await Shoe.exists({ user: req.user._id, active: true, retired: false });
    const shoe = await Shoe.create({ ...data, user: req.user._id, active: !hasActive || req.body.active === true });
    if (shoe.active) await setActive(req.user._id, shoe._id);
    res.status(201).json({ success: true, shoe: view(shoe) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

router.put('/:id', auth, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) return res.status(404).json({ error: 'No encontrada' });
    const shoe = await Shoe.findOne({ _id: req.params.id, user: req.user._id });
    if (!shoe) return res.status(404).json({ error: 'No encontrada' });
    Object.assign(shoe, cleanBody(req.body));
    if (shoe.warnKm >= shoe.limitKm) shoe.warnKm = Math.round(shoe.limitKm * 0.75);
    if (shoe.retired) shoe.active = false;
    await shoe.save();
    if (req.body.active === true && !shoe.retired) await setActive(req.user._id, shoe._id);
    const fresh = await Shoe.findById(shoe._id).lean();
    res.json({ success: true, shoe: view(fresh) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

router.delete('/:id', auth, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) return res.status(404).json({ error: 'No encontrada' });
    const r = await Shoe.deleteOne({ _id: req.params.id, user: req.user._id });
    if (!r.deletedCount) return res.status(404).json({ error: 'No encontrada' });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
module.exports.shoeStatus = shoeStatus;
