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

import openfl.display3D.Context3D;
import openfl.display3D.Context3DBufferUsage;
import openfl.display3D.Context3DProgramFormat;
import openfl.display3D.Context3DProgramType;
import openfl.display3D.Context3DTriangleFace;
import openfl.display3D.Context3DVertexBufferFormat;
import openfl.display3D.IndexBuffer3D;
import openfl.display3D.Program3D;
import openfl.display3D.VertexBuffer3D;
import openfl.geom.ColorTransform;
import openfl.geom.Matrix;
import openfl.geom.Matrix3D;
import openfl.utils.AGALMiniAssembler;
import openfl.utils.ByteArray;
import openfl.Vector;

import game.objects.Note;
import game.objects.Note.Sustain;

#if MODCHART_ALLOWED
import game.modchart.ModManager;
#end

import math.Vector3;

using flixel.util.FlxColorTransformUtil;

@:access(openfl.display3D.Context3D)
@:access(flixel.FlxCamera)
class TileRender extends FlxSprite
{
	static inline final PIXEL_OFFSET_X:Float = 5.0;
	static inline final MAX_TOTAL_SEGMENTS:Int = 48;

	static final sharedColorTransform:ColorTransform = new ColorTransform();
	static final sharedMatrix:Matrix = new Matrix();
	static final sharedMatrix3D:Matrix3D = new Matrix3D();
	static final sharedVec3_0:Vector3 = new Vector3(0.0, 0.0, 0.0);

	static var spineX:Vector<Float> = new Vector<Float>(64, false);
	static var spineY:Vector<Float> = new Vector<Float>(64, false);
	static var spineNX:Vector<Float> = new Vector<Float>(64, false);
	static var spineNY:Vector<Float> = new Vector<Float>(64, false);

    static var __c3dProgram:Null<Program3D> = null;
	static var __c3dVertexBuffer:Null<VertexBuffer3D> = null;
	static var __c3dIndexBuffer:Null<IndexBuffer3D> = null;
	static var __c3dVertexCapacity:Int = 0;
	static var __c3dIndexCapacity:Int = 0;

	static var _offsetX:Float = 0.0;
	static var _offsetY:Float = 0.0;

	private var sustainInterleaved:Vector<Float> = new Vector<Float>(512, false);
	private var sustainIndices:Vector<Int> = new Vector<Int>(192, false);

    private var _floatCapacity:Int = 512;
	private var _indexCapacity:Int = 192;

	public var tailAnim(default, set):Null<String> = null;
	public var segmentsPerTile:Int = !ClientPrefs.lowQuality ? 6 : 3;
	public var skew:FlxPoint = FlxPoint.get();

	private var tailFrame:Null<FlxFrame> = null;
	private var bodyFrame:Null<FlxFrame> = null;
	private var originalFrame:Null<FlxFrame> = null;

	private var tiles:Float = 0.0;
	private var tileCount:Int = 0;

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

	private static function ensureProgram(context3D:Context3D):Null<Program3D>
    {
        if (__c3dProgram != null) 
            return __c3dProgram;

        final vertexSource =
            "mov vt0.xy, va0.xy\n"
            + "mov vt0.z, vc4.x\n"
            + "mov vt0.w, vc4.w\n"
            + "m44 op, vt0, vc0\n"
            + "mov v0, va1\n";

        final fragmentSource =
            "tex ft0, v0, fs0 <2d,clamp,linear>\n"
            + "mul ft0, ft0, fc0\n"
            + "add oc, ft0, fc1\n";

        final assembler = new AGALMiniAssembler();
        final vsBytes:ByteArray = assembler.assemble("vertex", vertexSource);
        final fsBytes:ByteArray = assembler.assemble("fragment", fragmentSource);

        if (assembler.error != null && assembler.error != "")
            return null;

        final program = context3D.createProgram();
        program.upload(vsBytes, fsBytes);
        __c3dProgram = program;
        return __c3dProgram;
    }

	private static function buildOrthoMatrix(width:Float, height:Float, out:Matrix3D):Matrix3D
	{
		final sx = width != 0.0 ? 2.0 / width : 0.0;
		final sy = height != 0.0 ? -2.0 / height : 0.0;
		final raw = out.rawData;
		raw[0] = sx;   raw[1] = 0.0;  raw[2] = 0.0;  raw[3] = 0.0;
		raw[4] = 0.0;  raw[5] = sy;   raw[6] = 0.0;  raw[7] = 0.0;
		raw[8] = 0.0;  raw[9] = 0.0;  raw[10] = -1.0; raw[11] = 0.0;
		raw[12] = -1.0; raw[13] = 1.0; raw[14] = 0.0; raw[15] = 1.0;
		out.rawData = raw;
		return out;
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

	private inline function allocateStripBuffers(rings:Int, segs:Int):Void
	{
		final neededVertices = rings << 1;
		final neededFloats = neededVertices * 4;
		final neededIndices = segs * 6;

		if (_floatCapacity < neededFloats)
		{
			_floatCapacity = neededFloats + 256;
			sustainInterleaved = new Vector<Float>(_floatCapacity, false);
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

		sustainInterleaved.length = neededFloats;
		sustainIndices.length = neededIndices;
	}

	@:access(game.PlayState)
	private function drawBentSustain(pNote:Note, state:PlayState, modMgr:ModManager, pN:Int):Void
	{
		final context3D:Null<Context3D> = FlxG.stage?.context3D;
		final parentGraphic = _frame?.parent;
		final atlasTexture = parentGraphic?.bitmap?.getTexture(context3D);
		final program = context3D != null ? ensureProgram(context3D) : null;

		if (context3D == null || parentGraphic == null || atlasTexture == null || program == null || _frame == null)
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

		final totalSegs = FlxMath.minInt(MAX_TOTAL_SEGMENTS, FlxMath.maxInt(2, tileCount * segsPerTile));
		final totalRings = totalSegs + 1;
		final totalVertices = totalRings << 1;
		final totalIndices = totalSegs * 6;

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

		final invSegs = 1.0 / totalSegs;
		final sign = flipY ? 1.0 : -1.0;

		for (r in 0...totalRings)
		{
			final frac = r * invSegs;
			final t = flipY ? (1.0 - frac) : frac;
			final time = pointTimeBase + currentLengthMs * t;
			final td = songPos - time;

			final bent = modMgr.getPos(time, td * speedMult, td, cBeat, hNoteData, pN, headNote, null, sharedVec3_0);
			spineX[r] = bent.x + offX;
			spineY[r] = bent.y + offY;
		}

		headNote.active = oldActive;

		for (r in 0...totalRings)
		{
			final prev = r > 0 ? r - 1 : 0;
			final next = r < totalSegs ? r + 1 : totalSegs;

			final dx = spineX[next] - spineX[prev];
			final dy = spineY[next] - spineY[prev];
			final lenSq = dx * dx + dy * dy;

			if (lenSq > 0.000001)
			{
				final invLen = sign / Math.sqrt(lenSq);
				spineNX[r] = -dy * invLen;
				spineNY[r] = dx * invLen;
			}
			else
			{
				spineNX[r] = sign;
				spineNY[r] = 0.0;
			}
		}

		final activeTail = tailFrame ?? _frame;
		final invParentW = 1.0 / parentGraphic.width;
		final invParentH = 1.0 / parentGraphic.height;

		final uLeft = _frame.frame.x * invParentW;
		final uRight = (_frame.frame.x + _frame.frame.width) * invParentW;
		final u0 = flipX ? uRight : uLeft;
		final u1 = flipX ? uLeft : uRight;

		final bodyV0 = _frame.frame.y * invParentH;
		final bodyV1 = (_frame.frame.y + _frame.frame.height) * invParentH;
		final tailV0 = activeTail.frame.y * invParentH;
		final tailV1 = (activeTail.frame.y + activeTail.frame.height) * invParentH;

		final halfWidth = (_frame.frame.width * Math.abs(scale.x)) * 0.5;
		final hasSkew = (skew.x != 0.0 || skew.y != 0.0);
		final tanX = hasSkew ? Math.tan(skew.x * FlxAngle.TO_RAD) : 0.0;
		final tanY = hasSkew ? Math.tan(skew.y * FlxAngle.TO_RAD) : 0.0;

		final hasSeparateTail = (tailFrame != null && tileCount > 1);
		final tailStartTile = Math.max(0.0, tileCount - 1.0);

		var fIdx = 0;
		for (r in 0...totalRings)
		{
			final frac = r * invSegs;
			final t = flipY ? (1.0 - frac) : frac;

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

			final posTiles = t * tiles;
			var vCoord:Float;

			if (hasSeparateTail && posTiles >= tailStartTile)
			{
				final localTailT = FlxMath.bound((posTiles - tailStartTile) / Math.max(0.0001, tiles - tailStartTile), 0.0, 1.0);
				final tv = flipY ? (1.0 - localTailT) : localTailT;
				vCoord = tailV0 + (tailV1 - tailV0) * tv;
			}
			else
			{
				final bodySpan = hasSeparateTail ? tailStartTile : tiles;
				final bodyPos = hasSeparateTail ? Math.min(posTiles, bodySpan) : posTiles;
				final fracInTile = bodyPos - Math.floor(bodyPos);
				final isLastBodyTile = (Math.floor(bodyPos) == tileCount - 1) && (tiles < tileCount);
				var localV = fracInTile;
				if (isLastBodyTile)
				{
					final clipFrac = tileCount - tiles;
					localV = clipFrac + fracInTile * (1.0 - clipFrac);
				}
				final bv = flipY ? (1.0 - localV) : localV;
				vCoord = bodyV0 + (bodyV1 - bodyV0) * bv;
			}

			sustainInterleaved[fIdx++] = lx;
			sustainInterleaved[fIdx++] = ly;
			sustainInterleaved[fIdx++] = u0;
			sustainInterleaved[fIdx++] = vCoord;

			sustainInterleaved[fIdx++] = rx;
			sustainInterleaved[fIdx++] = ry;
			sustainInterleaved[fIdx++] = u1;
			sustainInterleaved[fIdx++] = vCoord;
		}

		var iIdx = 0;
		for (s in 0...totalSegs)
		{
			final bV = s << 1;
			sustainIndices[iIdx++] = bV;
			sustainIndices[iIdx++] = bV + 1;
			sustainIndices[iIdx++] = bV + 2;
			sustainIndices[iIdx++] = bV + 1;
			sustainIndices[iIdx++] = bV + 3;
			sustainIndices[iIdx++] = bV + 2;
		}

		if (__c3dVertexBuffer == null || __c3dVertexCapacity < totalVertices)
		{
			if (__c3dVertexBuffer != null) __c3dVertexBuffer.dispose();
			__c3dVertexCapacity = Std.int(Math.max(totalVertices, 128));
			__c3dVertexBuffer = context3D.createVertexBuffer(__c3dVertexCapacity, 4, Context3DBufferUsage.DYNAMIC_DRAW);
		}
		if (__c3dIndexBuffer == null || __c3dIndexCapacity < totalIndices)
		{
			if (__c3dIndexBuffer != null) __c3dIndexBuffer.dispose();
			__c3dIndexCapacity = Std.int(Math.max(totalIndices, 192));
			__c3dIndexBuffer = context3D.createIndexBuffer(__c3dIndexCapacity, Context3DBufferUsage.STATIC_DRAW);
		}

		__c3dVertexBuffer.uploadFromVector(sustainInterleaved, 0, totalVertices);
		__c3dIndexBuffer.uploadFromVector(sustainIndices, 0, totalIndices);

		final rMult = colorTransform?.redMultiplier ?? 1.0;
		final gMult = colorTransform?.greenMultiplier ?? 1.0;
		final bMult = colorTransform?.blueMultiplier ?? 1.0;
		final baseAlpha = colorTransform?.alphaMultiplier ?? 1.0;
		final rOff = (colorTransform?.redOffset ?? 0.0) / 255.0;
		final gOff = (colorTransform?.greenOffset ?? 0.0) / 255.0;
		final bOff = (colorTransform?.blueOffset ?? 0.0) / 255.0;
		final aOff = (colorTransform?.alphaOffset ?? 0.0) / 255.0;

		context3D.setCulling(Context3DTriangleFace.NONE);
		context3D.setDepthTest(false, ALWAYS);
		context3D.setBlendFactors(ONE, ONE_MINUS_SOURCE_ALPHA);
		context3D.setProgram(program);
		context3D.setTextureAt(0, atlasTexture);
		context3D.setVertexBufferAt(0, __c3dVertexBuffer, 0, Context3DVertexBufferFormat.FLOAT_2);
		context3D.setVertexBufferAt(1, __c3dVertexBuffer, 2, Context3DVertexBufferFormat.FLOAT_2);

		for (camera in cameras)
		{
			if (camera == null || !camera.visible || !camera.exists) continue;

			final camW = Math.max(1.0, camera.width * camera.zoom);
			final camH = Math.max(1.0, camera.height * camera.zoom);
			context3D.setProgramConstantsFromMatrix(Context3DProgramType.VERTEX, 0,
				buildOrthoMatrix(camW, camH, sharedMatrix3D), true);

			context3D.setProgramConstantsFromVector(Context3DProgramType.FRAGMENT, 0,
				Vector.ofArray([rMult, gMult, bMult, baseAlpha * camera.alpha]), 1);
			context3D.setProgramConstantsFromVector(Context3DProgramType.FRAGMENT, 1,
				Vector.ofArray([rOff, gOff, bOff, aOff]), 1);
            context3D.setProgramConstantsFromVector(Context3DProgramType.VERTEX, 4,
	            Vector.ofArray([0.0, 0.0, 0.0, 1.0]), 1);

			context3D.drawTriangles(__c3dIndexBuffer, 0, totalSegs * 2);
		}

		context3D.setVertexBufferAt(0, null);
		context3D.setVertexBufferAt(1, null);
		context3D.setTextureAt(0, null);
		context3D.setProgram(null);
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

		sustainInterleaved = null;
		sustainIndices = null;

		super.destroy();
	}
}