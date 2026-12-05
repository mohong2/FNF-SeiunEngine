package flixel.group;

import flixel.FlxCamera;
import Note;

/**
 * Note 组: 按轨道分组绘制。
 *
 * Flixel 的合批只复用"当前批次"(startQuadBatch 比较 _headTiles 的 graphic/shader/blend/
 * antialiasing), 而 Note 的生成顺序是轨道交错的。每个轨道一个共享 ColorSwap 着色器,
 * 交错绘制会让批次每画一条 Note 就断一次 —— 密集段上千条 Note 就是上千次 drawElements。
 *
 * 这里按轨道分桶绘制: 每帧单遍扫描成员, 把 Note 收进 laneData() 对应的桶(同轨道内保持
 * 成员相对顺序), 再逐桶绘制。同一轨道的 Note 使用同一个着色器和同一张图集, 连续绘制后
 * 整条轨道合并成一个批次。不同轨道之间 Flixel 音符不会互相重叠, 绘制顺序变化不可见。
 *
 * 轨道数不写死: 这个引擎支持 1K~18K (EKData.mania 0..17, Note.ammo 最大 18),
 * laneData() 最大 17, 所以桶按实际用到的轨道懒增长, 18K 谱面也不会漏画。
 * 桶数组跨帧复用, 稳定后每帧零分配。
 */
@:access(flixel.FlxCamera)
class NoteGroup extends FlxTypedGroup<Note>
{
	/** 跨帧复用的轨道桶, 下标 = laneData()。 */
	var _laneBuckets:Array<Array<Note>> = [];

	/** 本帧每个桶里的 Note 数量; 绘制后清零, 桶本身保留。 */
	var _laneCounts:Array<Int> = [];

	public function new(?maxSize:Int = 0)
	{
		super(maxSize);
	}

	override public function draw():Void
	{
		var oldDefaultCameras:Array<FlxCamera> = FlxCamera._defaultCameras;
		if (cameras != null)
			FlxCamera._defaultCameras = cameras;

		// 单遍扫描: 按轨道分桶 (桶内保持成员顺序, 即原来的绘制顺序)。
		var i:Int = 0;
		while (i < length)
		{
			var note:Note = members[i++];
			if (note == null || !note.exists || !note.visible)
				continue;

			var lane:Int = note.laneData();
			while (_laneBuckets.length <= lane)
			{
				_laneBuckets.push([]);
				_laneCounts.push(0);
			}

			var bucket:Array<Note> = _laneBuckets[lane];
			var count:Int = _laneCounts[lane];
			if (count < bucket.length)
				bucket[count] = note;
			else
				bucket.push(note);
			_laneCounts[lane] = count + 1;
		}

		// 逐轨道绘制: 同轨道同着色器 + 同图集, 当前批次能连续复用。
		var laneCount:Int = _laneCounts.length;
		for (lane in 0...laneCount)
		{
			var count:Int = _laneCounts[lane];
			if (count < 1)
				continue;

			var bucket:Array<Note> = _laneBuckets[lane];
			for (j in 0...count)
				bucket[j].draw();
			_laneCounts[lane] = 0;
		}

		FlxCamera._defaultCameras = oldDefaultCameras;
	}
}
