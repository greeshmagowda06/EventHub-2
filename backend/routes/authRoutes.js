import { Router } from 'express';
import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import User from '../models/User.js';
import { validateLogin, validateRegistration } from '../utils/validate.js';

const router = Router();

function createToken(userId) {
  const secret = process.env.JWT_SECRET;

  if (!secret) {
    throw new Error('JWT_SECRET is not configured');
  }

  return jwt.sign(
    { userId },
    secret,
    { expiresIn: '2h' }
  );
}

// REGISTER
router.post('/register', async (req, res, next) => {
  try {
    const validation = validateRegistration(req.body);

    if (validation.error) {
      return res.status(400).json({
        message: validation.error
      });
    }

    const { name, email, password } = validation.data;

    const existingUser = await User.findOne({
      email
    });

    if (existingUser) {
      return res.status(409).json({
        message: 'An account with this email already exists'
      });
    }

    const passwordHash = await bcrypt.hash(password, 12);

    const user = await User.create({
      name,
      email,
      password: passwordHash
    });

    return res.status(201).json({
      token: createToken(user._id.toString()),
      user: {
        id: user._id,
        name: user.name,
        email: user.email
      }
    });
  } catch (error) {
    next(error);
  }
});

// LOGIN
router.post('/login', async (req, res, next) => {
  try {
    const validation = validateLogin(req.body);

    if (validation.error) {
      return res.status(400).json({
        message: validation.error
      });
    }

    const { email, password } = validation.data;

    const user = await User.findOne({
      email
    }).select('+password');

    if (!user || !(await bcrypt.compare(password, user.password))) {
      return res.status(401).json({
        message: 'Invalid email or password'
      });
    }

    return res.json({
      token: createToken(user._id.toString()),
      user: {
        id: user._id,
        name: user.name,
        email: user.email
      }
    });
  } catch (error) {
    next(error);
  }
});

export default router;
