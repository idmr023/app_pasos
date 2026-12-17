const express = require('express');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const User = require('../models/User');
const auth = require('../middleware/auth');
const { deleteAccount, blockingEvents } = require('../services/accountDeletion');

const router = express.Router();

const validateUsername = (username) =>
  typeof username === 'string' && /^[a-zA-Z0-9_.]{3,20}$/.test(username.trim());

const validatePassword = (password) =>
  typeof password === 'string' && password.length >= 6 && password.length <= 128;

const ACCOUNT_TYPES = ['athlete', 'coach'];
// Los que se pueden elegir al crear la cuenta; el resto se gana por nivel.
const STARTER_AVATARS = ['runner', 'fire', 'star', 'crown'];

/** Datos del usuario que recibe la app (login, registro, perfil). */
function userView(user) {
  return {
    id: user._id,
    username: user.username,
    displayName: user.displayName,
    role: user.role,
    accountType: user.accountType || 'athlete',
    avatar: user.avatar,
    xp: user.xp,
    level: user.level,
    title: user.title,
    weight: user.weight,
    height: user.height,
    goal: user.goal,
    hasStrava: !!(user.strava && user.strava.accessToken)
  };
}

router.post('/register', async (req, res) => {
  try {
    const { username, password, displayName, accountType, avatar } = req.body;

    if (!validateUsername(username)) {
      return res.status(400).json({ error: 'El usuario debe tener entre 3 y 20 caracteres (letras, números, _ y .)' });
    }
    if (!validatePassword(password)) {
      return res.status(400).json({ error: 'La contraseña debe tener entre 6 y 128 caracteres' });
    }
    if (displayName !== undefined && (typeof displayName !== 'string' || displayName.trim().length < 2 || displayName.trim().length > 30)) {
      return res.status(400).json({ error: 'El nombre debe tener entre 2 y 30 caracteres' });
    }
    if (accountType !== undefined && !ACCOUNT_TYPES.includes(accountType)) {
      return res.status(400).json({ error: 'Tipo de cuenta inválido' });
    }
    if (avatar !== undefined && !STARTER_AVATARS.includes(avatar)) {
      return res.status(400).json({ error: 'Avatar inválido' });
    }

    const existingUser = await User.findOne({ username: username.trim() });
    if (existingUser) {
      return res.status(400).json({ error: 'El usuario ya existe' });
    }

    const hashedPassword = await bcrypt.hash(password, 10);
    const user = new User({
      username: username.trim(),
      password: hashedPassword,
      displayName: displayName ? displayName.trim() : username.trim(),
      accountType: accountType || 'athlete',
      avatar: avatar || 'runner',
      coachSince: accountType === 'coach' ? new Date() : null
    });
    await user.save();

    const token = jwt.sign(
      { userId: user._id, purpose: 'session' },
      process.env.JWT_SECRET,
      { expiresIn: '30d' }
    );

    res.status(201).json({
      token,
      user: userView(user)
    });
  } catch (error) {
    res.status(500).json({ error: 'Error al registrar usuario' });
  }
});

router.post('/login', async (req, res) => {
  try {
    const { username, password } = req.body;

    if (typeof username !== 'string' || typeof password !== 'string' || !username.trim() || !password) {
      return res.status(400).json({ error: 'Usuario o contraseña incorrectos' });
    }

    const user = await User.findOne({ username: username.trim() });
    if (!user) {
      return res.status(400).json({ error: 'Usuario o contraseña incorrectos' });
    }

    const validPassword = await bcrypt.compare(password, user.password);
    if (!validPassword) {
      return res.status(400).json({ error: 'Usuario o contraseña incorrectos' });
    }

    const token = jwt.sign(
      { userId: user._id, purpose: 'session' },
      process.env.JWT_SECRET,
      { expiresIn: '30d' }
    );

    res.json({
      token,
      user: userView(user)
    });
  } catch (error) {
    res.status(500).json({ error: 'Error al iniciar sesión' });
  }
});

router.get('/profile', auth, async (req, res) => {
  try {
    res.json({
      user: userView(req.user)
    });
  } catch (error) {
    res.status(500).json({ error: 'Error al obtener perfil' });
  }
});

// POST /api/auth/coach → entra por "Soy coach" con una cuenta de atleta:
// la marca como coach (idempotente). Ver docs/PUBLIC_WEB.md.
router.post('/coach', auth, async (req, res) => {
  try {
    if (req.user.accountType !== 'coach') {
      req.user.accountType = 'coach';
      req.user.coachSince = new Date();
      await req.user.save();
    }
    res.json({ user: userView(req.user) });
  } catch (error) {
    res.status(500).json({ error: 'No se pudo activar la cuenta de coach' });
  }
});

router.put('/profile', auth, async (req, res) => {
  try {
    const { displayName, avatar, weight, height, goal } = req.body;

    if (displayName !== undefined) {
      if (displayName.trim().length < 2 || displayName.trim().length > 30) {
        return res.status(400).json({ error: 'El nombre debe tener entre 2 y 30 caracteres' });
      }
      req.user.displayName = displayName.trim();
    }

    const validAvatars = ['runner', 'crown', 'fire', 'star', 'walker', 'marathon', 'ultra', 'legend', 'titan'];
    if (avatar !== undefined) {
      if (!validAvatars.includes(avatar)) {
        return res.status(400).json({ error: 'Avatar inválido' });
      }
      req.user.avatar = avatar;
    }

    if (weight !== undefined) {
      if (typeof weight !== 'number' || weight < 20 || weight > 500) {
        return res.status(400).json({ error: 'El peso debe estar entre 20 y 500 kg' });
      }
      req.user.weight = weight;
    }

    if (height !== undefined) {
      if (typeof height !== 'number' || height < 50 || height > 300) {
        return res.status(400).json({ error: 'La altura debe estar entre 50 y 300 cm' });
      }
      req.user.height = height;
    }

    const validGoals = ['lose_weight', 'gain_muscle', 'maintain', 'endurance', 'general'];
    if (goal !== undefined) {
      if (!validGoals.includes(goal)) {
        return res.status(400).json({ error: 'Meta inválida' });
      }
      req.user.goal = goal;
    }

    await req.user.save();

    res.json({
      user: userView(req.user)
    });
  } catch (error) {
    res.status(500).json({ error: 'Error al actualizar perfil' });
  }
});

router.put('/password', auth, async (req, res) => {
  try {
    const { currentPassword, newPassword } = req.body;

    if (typeof currentPassword !== 'string' || !currentPassword) {
      return res.status(400).json({ error: 'La contraseña actual es requerida' });
    }
    if (!validatePassword(newPassword)) {
      return res.status(400).json({ error: 'La contraseña debe tener entre 6 y 128 caracteres' });
    }

    const valid = await bcrypt.compare(currentPassword, req.user.password);
    if (!valid) {
      return res.status(400).json({ error: 'La contraseña actual es incorrecta' });
    }

    req.user.password = await bcrypt.hash(newPassword, 10);
    req.user.passwordChangedAt = new Date();
    await req.user.save();

    const token = jwt.sign(
      { userId: req.user._id, purpose: 'session' },
      process.env.JWT_SECRET,
      { expiresIn: '30d' }
    );

    res.json({ success: true, token });
  } catch (error) {
    res.status(500).json({ error: 'Error al cambiar la contraseña' });
  }
});

// POST /api/auth/delete-account { password } → borra la cuenta y sus datos, sin
// vuelta atrás. 409 si dejaría sin organizador un evento próximo con inscritos.
router.post('/delete-account', auth, async (req, res) => {
  try {
    const { password } = req.body;
    if (typeof password !== 'string' || !password) {
      return res.status(400).json({ error: 'Escribe tu contraseña para confirmar' });
    }
    if (!(await bcrypt.compare(password, req.user.password))) {
      return res.status(400).json({ error: 'La contraseña es incorrecta' });
    }
    const events = await blockingEvents(req.user._id);
    if (events.length) {
      return res.status(409).json({
        error: `Tienes eventos próximos con inscritos (${events.join(', ')}). Cancélalos o suma a alguien más al club antes de eliminar tu cuenta.`,
      });
    }
    await deleteAccount(req.user);
    res.json({ success: true });
  } catch (error) {
    console.error('Eliminar cuenta:', error.message);
    res.status(500).json({ error: 'No se pudo terminar de eliminar la cuenta. Inténtalo de nuevo.' });
  }
});

router.put('/security-question', auth, async (req, res) => {
  try {
    const { question, answer } = req.body;
    if (!question || !answer) {
      return res.status(400).json({ error: 'Pregunta y respuesta requeridas' });
    }
    req.user.securityQuestion = question;
    req.user.securityAnswer = await bcrypt.hash(answer.toLowerCase().trim(), 10);
    await req.user.save();
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: 'Error al guardar pregunta de seguridad' });
  }
});

router.get('/security-question/:username', async (req, res) => {
  try {
    const user = await User.findOne({ username: req.params.username });
    if (!user || !user.securityQuestion) {
      return res.status(404).json({ error: 'Usuario no encontrado o sin pregunta de seguridad' });
    }
    res.json({ question: user.securityQuestion });
  } catch (error) {
    res.status(500).json({ error: 'Error al obtener pregunta de seguridad' });
  }
});

router.post('/verify-security', async (req, res) => {
  try {
    const { username, answer } = req.body;
    const user = await User.findOne({ username });
    if (!user || !user.securityAnswer) {
      return res.status(404).json({ error: 'Usuario no encontrado o sin pregunta de seguridad' });
    }

    const valid = await bcrypt.compare(answer.toLowerCase().trim(), user.securityAnswer);
    if (!valid) {
      return res.status(403).json({ error: 'Respuesta incorrecta' });
    }

    const resetToken = jwt.sign(
      { userId: user._id, purpose: 'reset' },
      process.env.JWT_SECRET,
      { expiresIn: '15m' }
    );

    res.json({ resetToken });
  } catch (error) {
    res.status(500).json({ error: 'Error al verificar respuesta' });
  }
});

router.post('/reset-password', async (req, res) => {
  try {
    const { resetToken, newPassword } = req.body;

    if (!resetToken || !newPassword) {
      return res.status(400).json({ error: 'Token y nueva contraseña requeridos' });
    }

    const decoded = jwt.verify(resetToken, process.env.JWT_SECRET);
    if (decoded.purpose !== 'reset') {
      return res.status(403).json({ error: 'Token inválido' });
    }

    if (newPassword.length < 6) {
      return res.status(400).json({ error: 'La contraseña debe tener al menos 6 caracteres' });
    }

    const user = await User.findById(decoded.userId);
    if (!user) {
      return res.status(404).json({ error: 'Usuario no encontrado' });
    }

    user.password = await bcrypt.hash(newPassword, 10);
    user.passwordChangedAt = new Date();
    await user.save();

    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: 'Error al restablecer contraseña' });
  }
});

module.exports = router;
module.exports.userView = userView;
