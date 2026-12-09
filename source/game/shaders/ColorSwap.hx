package game.shaders;

import flixel.FlxG;
import flixel.system.FlxAssets.FlxShader;

class ColorSwap
{
	public var shader(default, null):ColorSwapShader = new ColorSwapShader();
	public var hue(default, set):Float = 0;
	public var saturation(default, set):Float = 0;
	public var brightness(default, set):Float = 0;
	public var daAlpha(default, set):Float = 1;
	public var flash(default, set):Float = 0;

	private function set_daAlpha(value:Float)
	{
		daAlpha = value;
		shader.daAlpha.value[0] = daAlpha;
		return daAlpha;
	}

	private function set_flash(value:Float)
	{
		flash = value;
		shader.flash.value[0] = flash;
		return flash;
	}

	private function set_hue(value:Float)
	{
		hue = value;
		shader.uTime.value[0] = hue;
		return hue;
	}

	private function set_saturation(value:Float)
	{
		saturation = value;
		shader.uTime.value[1] = saturation;
		return saturation;
	}

	private function set_brightness(value:Float)
	{
		brightness = value;
		shader.uTime.value[2] = brightness;
		return brightness;
	}

	public function new()
	{
		shader.uTime.value = [0, 0, 0];
		shader.daAlpha.value = [1];
		shader.flash.value = [0];
		shader.awesomeOutline.value = [false];
	}
}

class ColorSwapShader extends FlxShader
{
	@:glFragmentSource('
		#pragma header

		uniform vec3 uTime;
		uniform float daAlpha;
		uniform float flash;
		uniform bool awesomeOutline;

		vec3 rgb2hsv(vec3 c)
		{
			vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
			vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
			vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));

			float d = q.x - min(q.w, q.y);
			float e = 1.0e-10;
			return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
		}

		vec3 hsv2rgb(vec3 c)
		{
			vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
			vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
			return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
		}

		void main()
		{
			vec4 color = flixel_texture2D(bitmap, openfl_TextureCoordv);

			vec4 swagColor = vec4(rgb2hsv(color.rgb), color.a);
			swagColor.r += uTime.r;
			swagColor.g = clamp(swagColor.g + uTime.g, 0.0, 1.0);
			swagColor.b *= (1.0 + uTime.b);

			color = vec4(hsv2rgb(swagColor.rgb), swagColor.a);

			if (awesomeOutline)
			{
				vec2 size = vec2(3.0, 3.0);
				if (color.a <= 0.5)
				{
					float w = size.x / openfl_TextureSize.x;
					float h = size.y / openfl_TextureSize.y;

					if (flixel_texture2D(bitmap, vec2(openfl_TextureCoordv.x + w, openfl_TextureCoordv.y)).a != 0.0
						|| flixel_texture2D(bitmap, vec2(openfl_TextureCoordv.x - w, openfl_TextureCoordv.y)).a != 0.0
						|| flixel_texture2D(bitmap, vec2(openfl_TextureCoordv.x, openfl_TextureCoordv.y + h)).a != 0.0
						|| flixel_texture2D(bitmap, vec2(openfl_TextureCoordv.x, openfl_TextureCoordv.y - h)).a != 0.0)
					{
						color = vec4(1.0, 1.0, 1.0, 1.0);
					}
				}
			}

			if (flash != 0.0)
			{
				color = mix(color, vec4(1.0, 1.0, 1.0, 1.0), flash) * color.a;
			}

			color *= daAlpha;
			gl_FragColor = color;
		}
	')
	public function new()
	{
		super();
	}
}