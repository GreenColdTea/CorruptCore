package game.graphics;

import flixel.FlxG;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.graphics.frames.FlxFrame;
import flixel.math.FlxAngle;
import flixel.math.FlxRect;
import flixel.math.FlxMath;
import flixel.math.FlxPoint;
import flixel.util.FlxDestroyUtil;

import openfl.geom.ColorTransform;
import openfl.geom.Matrix;
import openfl.Vector;

import game.objects.Note;
import game.objects.Note.Sustain;

#if MODCHART_ALLOWED
import game.modchart.ModManager;
#end

import math.Vector3;

using flixel.util.FlxColorTransformUtil;

@:access(flixel.FlxCamera)
class TileRender extends FlxSprite
{
	static inline final PIXEL_OFFSET_X:Float = 5.0;
	static inline final MAX_TOTAL_SEGMENTS:Int = 256;

	static final sharedColorTransform:ColorTransform = new ColorTransform();
	static final sharedMatrix:Matrix = new Matrix();
	static final sharedVec3_0:Vector3 = new Vector3(0.0, 0.0, 0.0);

	static var spineX:Vector<Float> = new Vector<Float>(64, false);
	static var spineY:Vector<Float> = new Vector<Float>(64, false);
	static var spineNX:Vector<Float> = new Vector<Float>(64, false);
	static var spineNY:Vector<Float> = new Vector<Float>(64, false);

	static var _offsetX:Float = 0.0;
	static var _offsetY:Float = 0.0;

	private var sustainVertices:Vector<Float> = new Vector<Float>(256, false);
	private var sustainUvtData:Vector<Float> = new Vector<Float>(256, false);
	private var sustainIndices:Vector<Int> = new Vector<Int>(192, false);

	private var _floatCapacity:Int = 256;
	private var _indexCapacity:Int = 192;

	private var tailFrame:Null<FlxFrame> = null;
	private var bodyFrame:Null<FlxFrame> = null;
	private var originalFrame:Null<FlxFrame> = null;

	private var tiles:Float = 0.0;
	private var tileCount:Int = 0;

	public var tailAnim(default, set):Null<String> = null;
	public var segmentsPerTile:Int = !ClientPrefs.lowQuality ? 6 : 3;
	public var skew:FlxPoint = FlxPoint.get();

	#if MODCHART_ALLOWED
	public var parentNote:Null<Note> = null;
	#end

	public function new(?X:Float = 0.0, ?Y:Float = 0.0)
	{
		super(X, Y);
	}

	private function set_tailAnim(value:Null<String>):Null<String>
	{
		if (tailAnim != value)
		{
			tailAnim = value;
			updateTailFrame();
		}
		return value;
	}

	private inline function adjustFrame(frame:Null<FlxFrame>):Void
	{
		if (frame == null) return;
		frame.sourceSize.y -= 2.0;
		frame.frame.height -= 2.0;
		frame.frame.y += 1.0;
	}

	private function updateTailFrame():Void
	{
		if (frames == null || animation == null || tailAnim == null || !animation.exists(tailAnim)) return;

		final anim = animation.getByName(tailAnim);
		final curAnim = animation.curAnim;
		if (anim == null || curAnim == null) return;

		final rawTail = frames.frames[anim.frames[curAnim.curFrame]];
		if (rawTail != null)
		{
			tailFrame = rawTail.copyTo(tailFrame);
			adjustFrame(tailFrame);
		}
	}

	override public function draw():Void
	{
		if (alpha <= 0.0 || !visible || frames == null || tiles <= 0.0) return;

		#if MODCHART_ALLOWED
		if (tryDrawModchartMesh()) return;
		#end

		for (camera in cameras)
		{
			if (camera == null || !camera.visible || !camera.exists) continue;
			drawComplex(camera);
		}
	}

	#if MODCHART_ALLOWED
	private function tryDrawModchartMesh():Bool
	{
		final pNote:Null<Note> = parentNote ?? ((this is Sustain) ? (cast this : Sustain).parent : null);
		final state = PlayState.instance;
		final modMgr = state?.modManager;

		if (pNote == null || state == null || modMgr == null) return false;

		final playerNum = pNote.mustPress ? 0 : 1;
		final activeMods = modMgr.activeModInstances[playerNum];

		if (activeMods == null || activeMods.length == 0) return false;

		var hasPosMod = false;
		for (mod in activeMods)
		{
			if (!mod.ignorePos())
			{
				hasPosMod = true;
				break;
			}
		}
		if (!hasPosMod) return false;

		drawBentSustain(pNote, state, modMgr, playerNum);
		return true;
	}

	private inline function updateOffsets(swagWidth:Float, zoom:Float, isPixel:Bool, dScroll:Bool):Void
	{
		final outX = (swagWidth * 0.5 - this.x) - (isPixel ? PIXEL_OFFSET_X : 0.0);
		final yAdjustment = isPixel ? (dScroll ? -4.5 : -0.75) * zoom : (dScroll ? -3.5 : -4.0);

		_offsetX = outX;
		_offsetY = (swagWidth * 0.5) + yAdjustment - this.y;
	}

	private inline function ringPos(ring:Int, segsInTile:Int, clip:Float):Float
	{
		final tileIdx = FlxMath.minInt(Std.int(ring / segsInTile), tileCount - 1);
		final start:Float = tileIdx == 0 ? clip : tileIdx;
		return start + (tileIdx + 1 - start) * ((ring - tileIdx * segsInTile) / segsInTile);
	}

	private inline function allocateStripBuffers(rings:Int, segs:Int):Void
	{
		final neededFloats = segs * 8;
		final neededIndices = segs * 6;

		if (_floatCapacity < neededFloats)
		{
			_floatCapacity = neededFloats + 128;
			sustainVertices = new Vector<Float>(_floatCapacity, false);
			sustainUvtData = new Vector<Float>(_floatCapacity, false);
		}
		if (_indexCapacity < neededIndices)
		{
			_indexCapacity = neededIndices + 96;
			sustainIndices = new Vector<Int>(_indexCapacity, false);
		}
		if (spineX.length < rings)
		{
			final cap = rings + 16;
			spineX = new Vector<Float>(cap, false);
			spineY = new Vector<Float>(cap, false);
			spineNX = new Vector<Float>(cap, false);
			spineNY = new Vector<Float>(cap, false);
		}

		sustainVertices.length = neededFloats;
		sustainUvtData.length = neededFloats;
		sustainIndices.length = neededIndices;
	}

	@:access(game.PlayState)
	private function drawBentSustain(pNote:Note, state:PlayState, modMgr:ModManager, pN:Int):Void
	{
		var hasVisibleCamera = false;
		for (camera in cameras)
		{
			if (camera != null && camera.visible && camera.exists && camera.alpha > 0.0)
			{
				hasVisibleCamera = true;
				break;
			}
		}
		if (!hasVisibleCamera) return;

		final parentGraphic = _frame?.parent;

		if (parentGraphic == null || _frame == null)
		{
			for (camera in cameras)
			{
				if (camera == null || !camera.visible || !camera.exists) continue;
				drawComplex(camera);
			}
			return;
		}

		final isPixel = PlayState.isPixelStage;
		final zoom = PlayState.daPixelZoom;

		final rawSegs = isPixel ? Math.floor(segmentsPerTile / zoom) : segmentsPerTile;
		final segsPerTile = rawSegs < 1 ? 1 : rawSegs;

		final segsInTile = FlxMath.maxInt(1, FlxMath.minInt(segsPerTile, Std.int(MAX_TOTAL_SEGMENTS / tileCount)));
		final totalSegs = tileCount * segsInTile;
		final totalRings = totalSegs + 1;
		final clip = tileCount - tiles;

		allocateStripBuffers(totalRings, totalSegs);

		final tStuffVal = (this is Sustain) ? (cast this : Sustain).timeStuff : 0.0;
		final songPos = Conductor.songPosition;
		final currentLengthMs = Math.max(0.0, pNote.sustainLength - tStuffVal);
		final pointTimeBase = pNote.strumTime + tStuffVal;
		final cBeat = state.curDecBeat ?? 0.0;

		final speedMult = -0.45 * (state.songSpeed ?? 1.0) * pNote.multSpeed;
		final headNote = pNote.parent ?? pNote;
		final hNoteData = pNote.noteData;

		updateOffsets(Note.swagWidth, zoom, isPixel, ClientPrefs.downScroll);
		final offX = _offsetX;
		final offY = _offsetY;

		final oldActive = headNote.active;
		headNote.active = true;

		for (r in 0...totalRings)
		{
			final t = (ringPos(r, segsInTile, clip) - clip) / tiles;
			final time = pointTimeBase + currentLengthMs * t;
			final td = songPos - time;

			final bent = modMgr.getPos(time, td * speedMult, td, cBeat, hNoteData, pN, headNote, null, sharedVec3_0);
			spineX[r] = bent.x + offX;
			spineY[r] = bent.y + offY;
		}

		headNote.active = oldActive;

		for (r in 0...totalRings)
		{
			var inX = 0.0;
			var inY = 0.0;
			if (r > 0)
			{
				final dx = spineX[r] - spineX[r - 1];
				final dy = spineY[r] - spineY[r - 1];
				final len = Math.sqrt(dx * dx + dy * dy);
				if (len > 0.001)
				{
					inX = dx / len;
					inY = dy / len;
				}
			}

			var outX = 0.0;
			var outY = 0.0;
			if (r < totalSegs)
			{
				final dx = spineX[r + 1] - spineX[r];
				final dy = spineY[r + 1] - spineY[r];
				final len = Math.sqrt(dx * dx + dy * dy);
				if (len > 0.001)
				{
					outX = dx / len;
					outY = dy / len;
				}
			}

			final hasOut = outX != 0.0 || outY != 0.0;
			final refX = hasOut ? outX : inX;
			final refY = hasOut ? outY : inY;

			var tx = inX + outX;
			var ty = inY + outY;
			var tLen = Math.sqrt(tx * tx + ty * ty);
			if (tLen < 0.001)
			{
				tx = refX;
				ty = refY;
				tLen = Math.sqrt(tx * tx + ty * ty);
			}

			if (tLen < 0.001)
			{
				spineNX[r] = -1.0;
				spineNY[r] = 0.0;
				continue;
			}

			tx /= tLen;
			ty /= tLen;

			final miter = 1.0 / Math.max(0.35, tx * refX + ty * refY);
			spineNX[r] = ty * miter;
			spineNY[r] = -tx * miter;
		}

		final activeTail = tailFrame ?? _frame;
		final invParentW = 1.0 / parentGraphic.width;
		final invParentH = 1.0 / parentGraphic.height;

		final bodyLeft = _frame.frame.x * invParentW;
		final bodyRight = (_frame.frame.x + _frame.frame.width) * invParentW;
		final tailLeft = activeTail.frame.x * invParentW;
		final tailRight = (activeTail.frame.x + activeTail.frame.width) * invParentW;

		final bodyV0 = _frame.frame.y * invParentH;
		final bodyV1 = (_frame.frame.y + _frame.frame.height) * invParentH;
		final tailV0 = activeTail.frame.y * invParentH;
		final tailV1 = (activeTail.frame.y + activeTail.frame.height) * invParentH;

		final halfWidth = (_frame.frame.width * Math.abs(scale.x)) * 0.5;
		final hasSkew = (skew.x != 0.0 || skew.y != 0.0);
		final tanX = hasSkew ? Math.tan(skew.x * FlxAngle.TO_RAD) : 0.0;
		final tanY = hasSkew ? Math.tan(skew.y * FlxAngle.TO_RAD) : 0.0;

		var vIdx = 0;
		var iIdx = 0;
		for (q in 0...totalSegs)
		{
			final tileIdx = Std.int(q / segsInTile);
			final isTail = tileIdx == tileCount - 1;

			final leftU = isTail ? tailLeft : bodyLeft;
			final rightU = isTail ? tailRight : bodyRight;
			final u0 = flipX ? rightU : leftU;
			final u1 = flipX ? leftU : rightU;
			final v0 = isTail ? tailV0 : bodyV0;
			final v1 = isTail ? tailV1 : bodyV1;

			final baseVertex = q << 2;

			for (e in 0...2)
			{
				final r = q + e;

				final cx = spineX[r];
				final cy = spineY[r];
				final nx = spineNX[r] * halfWidth;
				final ny = spineNY[r] * halfWidth;

				var lx = cx - nx;
				var ly = cy - ny;
				var rx = cx + nx;
				var ry = cy + ny;

				if (hasSkew)
				{
					final slx = lx + ly * tanX;
					final sly = ly + lx * tanY;
					final srx = rx + ry * tanX;
					final sry = ry + rx * tanY;
					lx = slx; ly = sly;
					rx = srx; ry = sry;
				}

				final local = FlxMath.bound(ringPos(r, segsInTile, clip) - tileIdx, 0.0, 1.0);
				final vCoord = v0 + (v1 - v0) * (flipY ? 1.0 - local : local);

				sustainVertices[vIdx] = lx;
				sustainUvtData[vIdx++] = u0;
				sustainVertices[vIdx] = ly;
				sustainUvtData[vIdx++] = vCoord;

				sustainVertices[vIdx] = rx;
				sustainUvtData[vIdx++] = u1;
				sustainVertices[vIdx] = ry;
				sustainUvtData[vIdx++] = vCoord;
			}

			sustainIndices[iIdx++] = baseVertex;
			sustainIndices[iIdx++] = baseVertex + 1;
			sustainIndices[iIdx++] = baseVertex + 2;
			sustainIndices[iIdx++] = baseVertex + 1;
			sustainIndices[iIdx++] = baseVertex + 3;
			sustainIndices[iIdx++] = baseVertex + 2;
		}

		sharedColorTransform.redMultiplier = colorTransform?.redMultiplier ?? 1.0;
		sharedColorTransform.greenMultiplier = colorTransform?.greenMultiplier ?? 1.0;
		sharedColorTransform.blueMultiplier = colorTransform?.blueMultiplier ?? 1.0;
		sharedColorTransform.redOffset = colorTransform?.redOffset ?? 0.0;
		sharedColorTransform.greenOffset = colorTransform?.greenOffset ?? 0.0;
		sharedColorTransform.blueOffset = colorTransform?.blueOffset ?? 0.0;
		sharedColorTransform.alphaOffset = colorTransform?.alphaOffset ?? 0.0;

		final baseAlpha = colorTransform?.alphaMultiplier ?? 1.0;

		for (camera in cameras)
		{
			if (camera == null || !camera.visible || !camera.exists || camera.alpha <= 0.0) continue;

			sharedColorTransform.alphaMultiplier = baseAlpha * camera.alpha;
			getScreenPosition(_point, camera);

			camera.drawTriangles(parentGraphic, sustainVertices, sustainIndices, sustainUvtData, null, _point, blend, false, antialiasing,
				sharedColorTransform, shader);
		}
	}
	#end

	override private function drawComplex(camera:FlxCamera):Void
	{
		if (frames == null || _frame == null || tiles <= 0.0) return;

		_frame.prepareMatrix(_matrix, FlxFrameAngle.ANGLE_0, checkFlipX(), checkFlipY());
		_matrix.translate(-origin.x, -origin.y);
		_matrix.scale(scale.x, scale.y);

		if (skew.x != 0.0 || skew.y != 0.0)
		{
			sharedMatrix.identity();
			sharedMatrix.b = Math.tan(skew.y * FlxAngle.TO_RAD);
			sharedMatrix.c = Math.tan(skew.x * FlxAngle.TO_RAD);
			_matrix.concat(sharedMatrix);
		}

		if (bakedRotationAngle <= 0.0)
		{
			updateTrig();
			if (angle != 0.0) _matrix.rotateWithTrig(_cosAngle, _sinAngle);
		}

		getScreenPosition(_point, camera).subtract(offset.x, offset.y).add(origin.x, origin.y);
		_matrix.translate(_point.x, _point.y);

		sharedColorTransform.redMultiplier = colorTransform?.redMultiplier ?? 1.0;
		sharedColorTransform.greenMultiplier = colorTransform?.greenMultiplier ?? 1.0;
		sharedColorTransform.blueMultiplier = colorTransform?.blueMultiplier ?? 1.0;
		sharedColorTransform.alphaMultiplier = (colorTransform?.alphaMultiplier ?? 1.0) * camera.alpha;
		sharedColorTransform.redOffset = colorTransform?.redOffset ?? 0.0;
		sharedColorTransform.greenOffset = colorTransform?.greenOffset ?? 0.0;
		sharedColorTransform.blueOffset = colorTransform?.blueOffset ?? 0.0;
		sharedColorTransform.alphaOffset = colorTransform?.alphaOffset ?? 0.0;

		if (isPixelPerfectRender(camera))
		{
			_matrix.tx = Math.floor(_matrix.tx);
			_matrix.ty = Math.floor(_matrix.ty);
		}

		final hasRGB = sharedColorTransform.redMultiplier != 1.0 || sharedColorTransform.greenMultiplier != 1.0 || sharedColorTransform.blueMultiplier != 1.0;
		final hasOffsets = sharedColorTransform.alphaMultiplier != 1.0 || sharedColorTransform.redOffset != 0.0 || sharedColorTransform.greenOffset != 0.0
			|| sharedColorTransform.blueOffset != 0.0 || sharedColorTransform.alphaOffset != 0.0;

		final batch = camera.startQuadBatch(_frame.parent, hasRGB, hasOffsets, blend, antialiasing, shader);

		final bodyIndex = flipY ? tileCount - 1 : 0;
		final tailIndex = flipY ? 0 : tileCount - 1;
		final absScaleY = Math.abs(scale.y);

		if (flipY)
		{
			final tailOffset = (_frame.frame.height - (tailFrame?.frame.height ?? _frame.frame.height)) * absScaleY;
			_matrix.translate(tailOffset * _sinAngle, -tailOffset * _cosAngle);
		}

		for (i in 0...tileCount)
		{
			final frameToDraw = (i == tailIndex) ? (tailFrame ?? _frame) : _frame;

			var offsetAmount = (flipY ? _frame.frame.height : frameToDraw.frame.height) * absScaleY;
			if (i == bodyIndex && tiles < tileCount)
			{
				final clipReduction = frameToDraw.frame.height * (tileCount - tiles);

				final oldHeight = frameToDraw.frame.height;
				final oldY = frameToDraw.frame.y;

				frameToDraw.frame.height = oldHeight - clipReduction;
				frameToDraw.frame.y = oldY + clipReduction;

				if (flipY)
				{
					final clipOffset = clipReduction * absScaleY;
					_matrix.translate(clipOffset * _sinAngle, -clipOffset * _cosAngle);
				}

				batch.addQuad(frameToDraw, _matrix, sharedColorTransform);
				offsetAmount = frameToDraw.frame.height * absScaleY;

				frameToDraw.frame.height = oldHeight;
				frameToDraw.frame.y = oldY;
			}
			else
			{
				batch.addQuad(frameToDraw, _matrix, sharedColorTransform);
			}

			_matrix.translate(-offsetAmount * _sinAngle, offsetAmount * _cosAngle);
		}
	}

	override public function getScreenBounds(?newRect:FlxRect, ?camera:FlxCamera):FlxRect
	{
		newRect ??= FlxRect.get();
		camera ??= FlxG.camera;

		newRect.setPosition(x, y);

		if (pixelPerfectPosition) newRect.floor();

		_scaledOrigin.set(origin.x * scale.x, origin.y * scale.y);
		newRect.x += -Std.int(camera.scroll.x * scrollFactor.x) - offset.x + origin.x - _scaledOrigin.x;
		newRect.y += -Std.int(camera.scroll.y * scrollFactor.y) - offset.y + origin.y - _scaledOrigin.y;

		if (isPixelPerfectRender(camera)) newRect.floor();

		newRect.setSize(frameWidth * Math.abs(scale.x), height);

		return newRect.getRotatedBounds(angle, _scaledOrigin, newRect);
	}

	override private function set_frame(value:FlxFrame):FlxFrame
	{
		if (value == null || value == bodyFrame)
			return super.set_frame(value);

		originalFrame = value;

		bodyFrame = originalFrame.copyTo(bodyFrame);
		adjustFrame(bodyFrame);

		super.set_frame(bodyFrame);

		updateTailFrame();

		return bodyFrame;
	}

	override private function set_height(value:Float):Float
	{
		if (height == value || frames == null || _frame == null) return value;

		final safeValue = Math.max(0.1, value);
		final safeScaleY = Math.max(0.0001, Math.abs(scale.y));

		final tailHeight = (tailFrame?.frame.height ?? _frame.frame.height) * safeScaleY;
		tiles = safeValue <= tailHeight ? safeValue / tailHeight : (safeValue - tailHeight) / (_frame.frame.height * safeScaleY) + 1.0;

		tileCount = Math.ceil(tiles);
		if (tileCount < 1) tileCount = 1;

		return super.set_height(safeValue);
	}

	override public function destroy():Void
	{
		tailFrame = FlxDestroyUtil.destroy(tailFrame);
		bodyFrame = FlxDestroyUtil.destroy(bodyFrame);
		originalFrame = null;

		skew = FlxDestroyUtil.put(skew);

		sustainVertices = null;
		sustainUvtData = null;
		sustainIndices = null;

		super.destroy();
	}
}