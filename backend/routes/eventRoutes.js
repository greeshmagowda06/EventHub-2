
import { Router } from 'express';
import mongoose from 'mongoose';
import Event from '../models/Event.js';
import authMiddleware from '../middleware/authMiddleware.js';
import { validateEvent } from '../utils/validate.js';

const router = Router();

router.use(authMiddleware);

// GET all events belonging to the logged-in user
router.get('/', async (req, res, next) => {
  try {
    const events = await Event.find({
      createdBy: req.user.id
    }).sort({ date: 1 });

    res.json({ events });
  } catch (error) {
    next(error);
  }
});

// CREATE an event
router.post('/', async (req, res, next) => {
  try {
    const validation = validateEvent(req.body);

    if (validation.error) {
      return res.status(400).json({ message: validation.error });
    }

    const event = await Event.create({
      ...validation.data,
      createdBy: req.user.id
    });

    res.status(201).json({ event });
  } catch (error) {
    next(error);
  }
});

// UPDATE an event owned by the logged-in user
router.put('/:id', async (req, res, next) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({
        message: 'Invalid event ID'
      });
    }

    const validation = validateEvent(req.body);

    if (validation.error) {
      return res.status(400).json({ message: validation.error });
    }

    const event = await Event.findOneAndUpdate(
      {
        _id: req.params.id,
        createdBy: req.user.id
      },
      validation.data,
      {
        new: true,
        runValidators: true
      }
    );

    if (!event) {
      return res.status(404).json({
        message: 'Event not found'
      });
    }

    res.json({ event });
  } catch (error) {
    next(error);
  }
});

// DELETE an event owned by the logged-in user
router.delete('/:id', async (req, res, next) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) {
      return res.status(400).json({
        message: 'Invalid event ID'
      });
    }

    const event = await Event.findOneAndDelete({
      _id: req.params.id,
      createdBy: req.user.id
    });

    if (!event) {
      return res.status(404).json({
        message: 'Event not found'
      });
    }

    res.json({
      message: 'Event deleted successfully'
    });
  } catch (error) {
    next(error);
  }
});

export default router;
